from time import time
from typing import Literal
from uuid import UUID

from fastapi import APIRouter, Depends, Query
from pydantic import BaseModel, ConfigDict, Field

from app.core.store import identity, store
from app.features.flights.routes import Airport

router = APIRouter(prefix="/me", tags=["Compte"])


class Profile(BaseModel):
    model_config = ConfigDict(extra="forbid", str_strip_whitespace=True)
    display_name: str = Field(min_length=1, max_length=80)
    phone: str | None = Field(None, pattern=r"^\+[1-9][0-9]{7,14}$")
    home: Airport = "FIH"
    language: Literal["fr", "en", "ln", "sw"] = "fr"


@router.get("")
def me(uid: str = Depends(identity)):
    return {"uid": uid, "profile": store().get(uid, "profile")}


@router.put("")
def update(profile: Profile, uid: str = Depends(identity)):
    return store().change(uid, "profile", lambda _: profile.model_dump())


@router.get("/rewards")
def rewards(uid: str = Depends(identity)):
    """One demo point per confirmed USD, removed on cancellation."""
    return {"points": store().points(uid), "simulated": True}


@router.get("/notifications")
def notifications(
    after: UUID | None = None,
    limit: int = Query(20, ge=1, le=50),
    uid: str = Depends(identity),
):
    """Inbox grouped by booking, using the same cursor as travel history."""
    rows = store().page(uid, str(after) if after else "", limit + 1)
    items = []
    for row in rows[:limit]:
        events = row["events"]
        if row["status"] == "simulation" and row["expires_at"] <= int(time()):
            events = events + [{"type": "expired", "at": row["expires_at"]}]
        for event in events:
            items.append(
                {**event, "booking_id": row["id"], "reference": row["reference"]}
            )
    return {
        "items": sorted(items, key=lambda e: e["at"], reverse=True),
        "next": rows[limit - 1]["id"] if len(rows) > limit else None,
    }
