from datetime import date, datetime, timedelta
from zoneinfo import ZoneInfo
from typing import Literal

from fastapi import APIRouter
from pydantic import BaseModel, ConfigDict, Field, model_validator

router = APIRouter()
Airport = Literal["FIH", "FBM", "FKI", "KGL", "NBO", "JNB", "ADD", "ABJ"]
# Synthetic USD prices for interface tests only.
rates = dict(zip(Airport.__args__, [0, 145, 120, 190, 230, 280, 260, 320]))


class Search(BaseModel):
    model_config = ConfigDict(extra="forbid")
    origin: Airport
    destination: Airport
    departure: date
    inbound: date | None = None
    adults: int = Field(strict=True, ge=1, le=9)
    cabin: Literal["Economy", "Business"]

    @model_validator(mode="after")
    def validate_trip(self):
        today = datetime.now(ZoneInfo("Africa/Kinshasa")).date()
        if self.origin == self.destination:
            raise ValueError("Choisissez deux villes différentes.")
        if (
            not today
            < self.departure
            <= (self.inbound or self.departure)
            <= today + timedelta(days=365)
        ):
            raise ValueError("Dates invalides.")
        if self.inbound == self.departure:
            raise ValueError("Retour dès le lendemain.")
        return self


@router.post("/flights/search")
def search(query: Search):
    base = rates[query.origin] + rates[query.destination]
    multiplier = query.adults * (2 if query.inbound else 1)
    if query.cabin == "Business":
        multiplier *= 2
    return [
        dict(
            slot=i,
            outbound=time,
            returning=back if query.inbound else None,
            total=(base + i * 35) * multiplier,
            currency="USD",
            simulated=True,
        )
        for i, (time, back) in enumerate([("08:15", "14:30"), ("16:40", "18:20")])
    ]


cities = {
    "FIH": "Kinshasa",
    "FBM": "Lubumbashi",
    "FKI": "Kisangani",
    "KGL": "Kigali",
    "NBO": "Nairobi",
    "JNB": "Johannesburg",
    "ADD": "Addis-Abeba",
    "ABJ": "Abidjan",
}


@router.get("/airports")
def airports(q: str = ""):
    return [
        {"code": k, "city": v}
        for k, v in cities.items()
        if q.casefold() in f"{k} {v}".casefold()
    ]
