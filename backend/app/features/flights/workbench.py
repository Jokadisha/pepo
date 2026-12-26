"""Validate a GDS itinerary in a temporary workbench. Discard unless an explicit operation takes ownership."""

import os
import re
from uuid import UUID

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, ConfigDict

from app.core.store import identity
from app.features.flights.travelport import (
    AIR,
    PARSE_ERRORS,
    invalid,
    price_payload,
    read_price,
)

router = APIRouter(tags=["Travelport préproduction"])
SESSION = AIR + "book/session/reservationworkbench"
EMPTY = {"ReservationID": {}}


def traveler(index):
    return {
        "Traveler": {
            "@type": "Traveler",
            "passengerTypeCode": "ADT",
            "PersonName": {
                "@type": "PersonNameDetail",
                "Given": "TEST" + chr(65 + index),
                "Surname": "MPEPOTEST",
            },
            "Telephone": [
                {
                    "@type": "Telephone",
                    "countryAccessCode": "1",
                    "areaCityCode": "202",
                    "phoneNumber": "5550100",
                    "role": "Home",
                }
            ],
            "Email": [{"value": "test@example.invalid"}],
        }
    }


def check(provider, uid, key, prepare=None):
    transferred = False
    ref, count, expected, currency, _ = provider.lookup(uid, "quote", key, consume=True)
    try:
        session = provider.request(SESSION, EMPTY)["ReservationResponse"][
            "Reservation"
        ]["Identifier"]["value"]
        if not re.fullmatch(r"[a-zA-Z0-9_-]{1,128}", session):
            raise ValueError
    except PARSE_ERRORS:
        raise invalid() from None
    try:
        for i in range(count):
            data = provider.request(
                AIR + f"book/traveler/reservationworkbench/{session}/travelers",
                traveler(i),
            )
            if not data["TravelerResponse"]["Traveler"]["Identifier"]["value"]:
                raise ValueError
        result = provider.request(
            AIR
            + f"book/airoffer/reservationworkbench/{session}/offers/buildfromcatalogproductofferings",
            price_payload(ref),
        )
        if not result["OfferListResponse"]["OfferID"][0]["Identifier"]["value"]:
            raise ValueError
        reservation = provider.request(SESSION + "/" + session, None, "GET")[
            "ReservationResponse"
        ]["Reservation"]
        if len(reservation["Traveler"]) != count or len(reservation["Offer"]) != 1:
            raise ValueError
        actual, unit = read_price(reservation["Offer"][0]["Price"])
        if (actual, unit) != (expected, currency):
            raise HTTPException(409, "Tarif modifié, relancer la recherche")
        if prepare is not None:
            commit = prepare(session, actual, unit)
            transferred = True
            return commit()
    except PARSE_ERRORS:
        raise invalid() from None
    finally:
        if not transferred:
            try:
                provider.request(SESSION + "/" + session, EMPTY, "DELETE")
            except HTTPException:
                raise HTTPException(
                    502,
                    "Fermeture de session non confirmée. Vérifier la sandbox avant toute nouvelle tentative.",
                ) from None
    return {
        "verified": True,
        "travelers": count,
        "total": format(actual, "f"),
        "currency": unit,
        "discarded": True,
        "booked": False,
    }


class CheckRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    quote_id: UUID


@router.post("/flights/travelport/check")
def validate_workbench(
    data: CheckRequest, request: Request, uid: str = Depends(identity)
):
    if os.getenv("TRAVELPORT_CHECK") != "1":
        raise HTTPException(403, "Vérification temporaire désactivée")
    return check(request.app.state.travelport, uid, data.quote_id)
