"""Operator-only PP holds with operator-entered travelers. No payment or issuance."""

from datetime import datetime, timezone
import os
import re
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException, Request

from app.core.store import identity, store
from app.features.payments.pricing import breakdown
from app.features.flights.travelport import AIR, PARSE_ERRORS, invalid, read_price
from app.features.flights.workbench import CheckRequest, check

router = APIRouter(prefix="/flights/travelport/holds", tags=["Réservations"])
BOOK = AIR + "book/reservation/reservations/"


def operator(uid: str = Depends(identity)):
    if (
        uid == "local-demo"
        or not uid
        or uid != os.getenv("TRAVELPORT_OPERATOR_UID")
        or os.getenv("FIREBASE_AUTH_EMULATOR_HOST")
        or os.getenv("FIRESTORE_EMULATOR_HOST")
    ):
        raise HTTPException(403, "Opérateur sandbox requis")
    return uid


def namespace(uid):
    # Longer than the maximum Firebase UID. Never mixed with demo bookings.
    return "travelport-pp/" + "_" * 128 + uid


def locator(receipts, kind):
    for receipt in receipts:
        node = receipt.get(kind, {}).get("Locator", {})
        if node.get("source") == "1G" and re.fullmatch(
            "[A-Z0-9]{6}", node.get("value", "")
        ):
            return node["value"]
    raise invalid()


def verify(data, total, unit):
    reservation = data["ReservationResponse"]["Reservation"]
    receipts = reservation["Receipt"]
    for receipt in receipts:
        for status in receipt.get("OfferStatus", {}).get("StatusAir", []):
            if status.get("value") == "Rejected":
                raise invalid()
    offers = reservation["Offer"]
    if len(offers) != 1 or read_price(offers[0]["Price"]) != (total, unit):
        raise invalid()
    return locator(receipts, "Confirmation")


def public(row):
    result = {k:v for k,v in row.items() if k not in ("attempt","session","retail","payment_request")}
    result.pop("reward", None)
    if row.get("retail"):
        result.update(row["retail"])
    if row.get("redemption") and row.get("status")!="cancelled":
        result["before_credit"]=result["total"]
        result["total"]=row["redemption"]["due"]
    elif row.get("status")=="cancelled":
        result.pop("redemption",None)
    return result


def transition(uid, key, cancel, action):
    attempt = str(uuid4())
    owner = namespace(uid)

    def claim(row):
        if cancel and not row:
            raise HTTPException(404, "Dossier inconnu")
        if row and (not cancel or row["status"] != "held"):
            return row
        return {
            **(row or {}),
            "id": key,
            "status": "cancel_pending" if cancel else "commit_pending",
            "attempt": attempt,
        }

    row = store().change(owner, key, claim)
    if row["attempt"] != attempt:
        return public(row)

    def save(**fields):
        def update(current):
            if current["attempt"] != attempt:
                raise HTTPException(409, "Conflit de dossier")
            if "status" in fields:
                event = {"status": fields["status"], "at": datetime.now(timezone.utc).isoformat()}
                fields["events"] = [*current.get("events", []), event]
            return {**current, **fields}

        return store().change(owner, key, update)

    try:
        outcome = action(row, save)
    except (HTTPException, *PARSE_ERRORS) as error:
        if isinstance(error, HTTPException) and error.status_code == 409 and not cancel:
            save(status="price_changed")
            raise
        save(status="manual_review")
        raise HTTPException(
            502,
            "État incertain. Contrôler le dossier dans Travelport avant toute autre opération.",
        ) from None
    return public(save(**outcome))


@router.post("")
def hold(data: CheckRequest, request: Request, uid: str = Depends(operator)):
    key = str(data.quote_id)
    provider = request.app.state.travelport
    previous = store().get(namespace(uid), key)
    if previous:
        return public(previous)
    _, adults, _, _, itinerary = provider.lookup(uid, "quote", key)

    if adults != len(data.passengers):
        raise HTTPException(422, "Nombre de passagers incorrect")

    def execute(row, save):
        def prepare(session, total, unit):
            save(session=session, retail=breakdown(total,unit), total=str(total), currency=unit, adults=adults, outbound=itinerary["outbound"], inbound=itinerary["inbound"])

            def commit():
                result = provider.request(BOOK + session, None)
                return {"status": "held", "locator": verify(result, total, unit)}

            return commit

        return check(provider, uid, data, prepare)

    return transition(uid, key, False, execute)


@router.get("/{key}")
def retrieve(key: UUID, request: Request, uid: str = Depends(operator)):
    row = store().get(namespace(uid), str(key))
    if not row:
        raise HTTPException(404, "Dossier inconnu")
    if row["status"] == "held":
        confirm(request.app.state.travelport, row)
    return public(row)


def confirm(provider, row):
    from decimal import Decimal

    try:
        response = provider.request(BOOK + row["locator"], None, "GET")
        if verify(response, Decimal(row["total"]), row["currency"]) != row["locator"]:
            raise invalid()
    except PARSE_ERRORS:
        raise invalid() from None


@router.delete("/{key}")
def cancel(key: UUID, request: Request, uid: str = Depends(operator)):
    provider = request.app.state.travelport

    def execute(row, save):
        confirm(provider, row)
        code = row["locator"]
        response = provider.request(AIR + f"receipt/reservations/{code}/receipts", None)
        receipts = response["ReceiptListResponse"]["ReceiptID"]
        if locator(receipts, "Cancellation") != code:
            raise invalid()
        return {"status": "cancelled"}

    return transition(uid, str(key), True, execute)
