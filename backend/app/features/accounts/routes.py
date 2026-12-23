from typing import Literal

from fastapi import APIRouter, Depends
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
