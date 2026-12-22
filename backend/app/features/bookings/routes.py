import os
from uuid import UUID
from threading import Lock
from typing import Literal

from fastapi import APIRouter, HTTPException
from pydantic import BaseModel, ConfigDict

from app.features.flights.routes import Search, search

router = APIRouter()
memory = {}
lock = Lock()
mode = os.getenv("MPEPO_STORE", "memory")
if mode == "firebase":
    import firebase_admin
    from firebase_admin import firestore
    firebase_admin.initialize_app()
    collection = firestore.client().collection("mpepo_demo")
elif mode != "memory":
    raise RuntimeError("Unknown MPEPO_STORE")


class Booking(BaseModel):
    model_config = ConfigDict(extra="forbid")
    trip: Search
    slot: Literal[0, 1]
    request_id: UUID


@router.post("/bookings")
def reserve(data: Booking):
    key = str(data.request_id)
    record = dict(reference="DEMO-" + key[:8].upper(),
                  trip=data.trip.model_dump(mode="json"),
                  offer=search(data.trip)[data.slot], status="simulation")
    if mode == "firebase":
        from google.api_core.exceptions import AlreadyExists
        doc = collection.document(key)
        try:
            doc.create(record)
            return record
        except AlreadyExists:
            existing = doc.get().to_dict()
    else:
        with lock:
            existing = memory.setdefault(key, record)
    if existing != record:
        raise HTTPException(409, "Identifiant déjà utilisé.")
    return existing
