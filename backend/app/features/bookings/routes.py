from datetime import UTC, datetime, timezone
from typing import Annotated, Literal
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, ConfigDict, Field, model_validator

from app.core.store import identity, store
from app.features.flights.routes import Search, search

router = APIRouter(tags=["Réservations"])
Service = Literal["lounge", "assistance", "extra_bag"]
FEES = {"lounge": 45, "assistance": 25, "extra_bag": 35}


def now():
    return int(datetime.now(UTC).timestamp())


class Strict(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)


class Itinerary(Strict):
    trip: Search
    slot: Annotated[int, Field(strict=True, ge=0, le=1)]
    services: list[Service] = Field(default_factory=list, max_length=3)

    @model_validator(mode="after")
    def distinct(self):
        if len(set(self.services)) != len(self.services):
            raise ValueError("Duplicate service")
        return self


class Booking(Itinerary):
    request_id: UUID
    expected_total: int | None = Field(None, ge=0, strict=True)


class Passenger(Strict):
    given_name: str = Field(min_length=1, max_length=60)
    family_name: str = Field(min_length=1, max_length=60)


class Manifest(Strict):
    passengers: list[Passenger] = Field(min_length=1, max_length=9)


@router.get("/services")
def services():
    return {"per_adult_per_booking_usd": FEES, "simulated": True}


@router.post("/flights/quote")
def quote(data: Itinerary):
    offer = search(data.trip)[data.slot]
    fees = {s: FEES[s] * data.trip.adults for s in data.services}
    return {
        "offer": offer,
        "fees": fees,
        "total": offer["total"] + sum(fees.values()),
        "currency": "USD",
    }


def required(value):
    if not value:
        raise HTTPException(404, "Booking not found")
    if value["status"] == "simulation" and now() >= value["expires_at"]:
        value["status"] = "expired"
    return value


def pending(value):
    if required(value)["status"] != "simulation":
        raise HTTPException(409, "Booking is no longer pending")


@router.post("/bookings")
def reserve(data: Booking, uid: str = Depends(identity)):
    key = str(data.request_id)

    def create(existing):
        price = quote(data)
        trip = data.trip.model_dump(mode="json")
        if data.expected_total is not None and data.expected_total != price["total"]:
            raise HTTPException(409, "Revalidate price")
        if existing:
            if (
                existing["trip"] != trip
                or existing["offer"]["slot"] != data.slot
                or set(existing["fees"]) != set(data.services)
            ):
                raise HTTPException(409, "Request ID already used")
            return required(existing)
        timestamp = now()
        return dict(
            **price,
            id=key,
            reference="DEMO-" + uuid4().hex[:12].upper(),
            trip=trip,
            status="simulation",
            created_at=timestamp,
            expires_at=timestamp + 900,
            passengers=[],
            payment=None,
            events=[{"type": "created", "at": timestamp}],
        )

    return store().change(uid, key, create)


@router.get("/bookings")
def history(
    after: UUID | None = None,
    limit: int = Query(20, ge=1, le=50),
    uid: str = Depends(identity),
):
    rows = store().page(uid, str(after) if after else "", limit + 1)
    return {
        "items": [required(row) for row in rows[:limit]],
        "next": rows[limit - 1]["id"] if len(rows) > limit else None,
    }


@router.get("/bookings/{booking_id}")
def booking(booking_id: UUID, uid: str = Depends(identity)):
    return required(store().get(uid, str(booking_id)))


@router.put("/bookings/{booking_id}/passengers")
def passengers(booking_id: UUID, data: Manifest, uid: str = Depends(identity)):
    def save(value):
        pending(value)
        if len(data.passengers) != value["trip"]["adults"]:
            raise HTTPException(422, "One passenger per adult required")
        value.update(data.model_dump())
        return value

    return store().change(uid, str(booking_id), save)


@router.post("/bookings/{booking_id}/cancel")
def cancel(booking_id: UUID, uid: str = Depends(identity)):
    def apply(value):
        status = required(value)["status"]
        if status == "cancelled":
            return value
        if status == "expired":
            raise HTTPException(409, "Expired")
        if status == "confirmed_demo":
            value["payment"]["status"] = "refunded_demo"
            value["payment"]["refunded_at"] = now()
        value["status"] = "cancelled"
        value["events"].append({"type": "cancelled", "at": now()})
        return value

    return store().change(uid, str(booking_id), apply)
