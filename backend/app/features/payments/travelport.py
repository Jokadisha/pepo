"""Air v11 PP only. No card data accepted over the mobile API."""

import os
import re
from datetime import UTC, datetime
from decimal import Decimal
from typing import Literal
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, ConfigDict, Field

from app.core.store import store
from app.features.payments.pricing import breakdown
from app.features.flights.holds import BOOK, namespace, operator, public, verify
from app.features.flights.travelport import AIR, PARSE_ERRORS, invalid
from app.features.flights.workbench import EMPTY, SESSION

router = APIRouter(prefix="/flights/travelport/holds", tags=["Cartes de test GDS"])
CODES = {"visa": "VI", "mastercard": "CA"}


class CardPayment(BaseModel):
    model_config = ConfigDict(extra="forbid")
    request_id: UUID
    brand: Literal["visa", "mastercard"]
    expected_total: str = Field(pattern=r"^[0-9]{1,11}(\.[0-9]{1,2})?$")
    currency: Literal["GBP", "USD", "EUR", "CDF"]


def card(brand):
    prefix = "TRAVELPORT_TEST_" + brand.upper() + "_"
    number = os.environ.get(prefix + "NUMBER", "")
    expiry = os.environ.get(prefix + "EXPIRY", "")
    holder = os.environ.get(prefix + "HOLDER", "")
    now = datetime.now(UTC)
    if not (
        re.fullmatch(r"[0-9]{16}", number)
        and (
            number.startswith("4")
            if brand == "visa"
            else 51 <= int(number[:2]) <= 55 or 2221 <= int(number[:4]) <= 2720
        )
        and re.fullmatch(r"(0[1-9]|1[0-2])[0-9]{2}", expiry)
        and (2000 + int(expiry[2:]), int(expiry[:2])) >= (now.year, now.month)
        and re.fullmatch(r"[A-Za-z][A-Za-z .'-]{1,59}", holder)
    ):
        raise HTTPException(503, "Carte de test absente ou invalide")
    return {
        "@type": "PaymentCardDetail",
        "id": "card1",
        "expireDate": expiry,
        "CardType": "Credit",
        "CardCode": CODES[brand],
        "CardHolderName": holder,
        "CardNumber": {"@type": "CardNumber", "PlainText": number},
    }


def identifier(value):
    if not isinstance(value, str) or not re.fullmatch(r"[A-Za-z0-9_.:-]{1,256}", value):
        raise invalid()
    return {"authority": "Travelport", "value": value}


def apply(provider, session, offer, row, details):
    ref = "fop1"
    fop = {
        "id": ref,
        "FormOfPaymentRef": ref,
        "Identifier": identifier(str(uuid4())),
        "PaymentCard": details,
    }
    response = provider.request(
        AIR + f"payment/reservationworkbench/{session}/formofpayment",
        {"FormOfPaymentPaymentCard": fop},
    )
    fop_id = identifier(response["FormOfPaymentResponse"]["Identifier"]["value"])
    oid = offer["id"]
    payment = {
        "id": "payment1",
        "Identifier": identifier(row["attempt"]),
        "FormOfPaymentIdentifier": {
            "id": ref,
            "FormOfPaymentRef": ref,
            "Identifier": fop_id,
        },
        "OfferIdentifier": [
            {
                "id": oid,
                "offerRef": oid,
                "Identifier": identifier(offer["Identifier"]["value"]),
            }
        ],
        "Amount": {
            "code": row["currency"],
            "minorUnit": 2,
            "currencySource": "Charged",
            "value": format(Decimal(row["total"]), ".2f"),
        },
    }
    response = provider.request(
        AIR + f"paymentoffer/reservationworkbench/{session}/payments",
        {"Payment": payment},
    )
    identifier(response["PaymentResponse"]["Payment"]["Identifier"]["value"])


def issued(data, row, count):
    if verify(data, Decimal(row["total"]), row["currency"]) != row["locator"]:
        raise invalid()
    res = data["ReservationResponse"]["Reservation"]
    tickets = [
        doc["Number"]
        for receipt in res["Receipt"]
        if receipt.get("@type") == "ReceiptPayment"
        and res["Offer"][0]["id"] in receipt.get("OfferRef", [])
        for doc in receipt.get("Document", [])
        if doc.get("@type") == "DocumentTicket"
    ]
    if (
        len(tickets) != count
        or len(set(tickets)) != count
        or not all(re.fullmatch(r"[0-9]{13}", t) for t in tickets)
    ):
        raise invalid()
    return tickets


def charge(provider, row, details, save):
    response = provider.request(
        SESSION + "/buildfromlocator?Locator=" + row["locator"], None
    )
    res = response["ReservationResponse"]["Reservation"]
    session = response["ReservationResponse"]["Identifier"]["value"]
    if not re.fullmatch("[a-zA-Z0-9_-]{1,128}", session):
        raise invalid()
    committing = False
    try:
        save(session=session)
        if verify(response, Decimal(row["total"]), row["currency"]) != row["locator"]:
            raise invalid()
        if (
            res.get("Payment")
            or res.get("FormOfPayment")
            or any(
                r.get("@type") == "ReceiptPayment" or r.get("Document")
                for r in res["Receipt"]
            )
        ):
            raise invalid()
        count = len(res["Traveler"])
        offer = res["Offer"][0]
        if (
            offer.get("ContentSource") != "GDS"
            or not count
            or not offer["id"]
            or not offer["Identifier"]["value"]
        ):
            raise invalid()
        apply(provider, session, offer, row, details)
        save(status="ticket_pending")
        committing = True
        provider.request(BOOK + session, None)
        return issued(provider.request(BOOK + row["locator"], None, "GET"), row, count)
    finally:
        if not committing:
            provider.request(SESSION + "/" + session, EMPTY, "DELETE")


@router.post("/{key}/card")
def pay(key: UUID, data: CardPayment, request: Request, uid: str = Depends(operator)):
    if os.getenv("TRAVELPORT_TEST_TICKETING") != "1":
        raise HTTPException(403, "Émission de test désactivée")
    db = store()
    owner = namespace(uid)
    key = str(key)
    attempt = str(uuid4())

    def claim(row):
        if not row:
            raise HTTPException(404, "Dossier inconnu")
        if row.get("currency") != data.currency or Decimal(
            row["redemption"]["due"] if row.get("redemption") else breakdown(row["total"],row["currency"])["total"]
        ) != Decimal(data.expected_total):
            raise HTTPException(409, "Devis différent")
        if (
            row.get("payment_request") == str(data.request_id)
            and row.get("brand") == data.brand
        ):
            return row
        if row["status"] != "held":
            raise HTTPException(409, "Dossier indisponible pour le paiement")
        return {
            **row,
            "attempt": attempt,
            "brand": data.brand,
            "payment_request": str(data.request_id),
            "status": "payment_pending",
        }

    # Check configuration before claiming. Only the opaque request ID is persisted.
    details = card(data.brand)
    row = db.change(owner, key, claim)
    if row["attempt"] != attempt:
        return public(row)

    def save(**fields):
        def update(current):
            if current["attempt"] != attempt:
                raise HTTPException(409, "Conflit de dossier")
            return {**current, **fields}

        return db.change(owner, key, update)

    try:
        tickets = charge(request.app.state.travelport, row, details, save)
    except (HTTPException, *PARSE_ERRORS):
        save(status="manual_review")
        raise HTTPException(
            502,
            "Paiement ou émission non confirmé. Vérifier le dossier avant toute reprise.",
        ) from None
    receipt = row.get("retail") or breakdown(row["total"], row["currency"])
    return public(save(status="ticketed_pp", tickets=tickets, retail=receipt,
                       issued_at=datetime.now(UTC).isoformat(), fee_state="not_collected_pp"))
