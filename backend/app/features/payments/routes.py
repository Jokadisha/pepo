from typing import Literal
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException
from pydantic import Field

from app.core.store import identity, store
from app.features.bookings.routes import Strict, now, pending, required

router = APIRouter(prefix="/bookings/{booking_id}", tags=["Paiements fictifs"])


class Payment(Strict):
    request_id: UUID
    method: Literal["mpesa", "airtel_money", "orange_money", "card"]
    expected_total: int = Field(strict=True, gt=0)
    currency: Literal["USD"]


@router.post("/payments/simulate")
def simulate(booking_id: UUID, data: Payment, uid: str = Depends(identity)):
    def apply(value):
        previous = required(value)["payment"]
        request = data.model_dump(mode="json")
        if previous:
            if previous["request"] == request:
                return value
            raise HTTPException(409, "Payment already recorded")
        pending(value)
        if not value["passengers"] or value["total"] != data.expected_total:
            raise HTTPException(409, "Check passengers and total")
        timestamp = now()
        value["payment"] = {
            "request": request,
            "id": "SIM-" + uuid4().hex,
            "status": "paid_demo",
            "at": timestamp,
            "amount": value["total"],
            "currency": "USD",
        }
        value["status"] = "confirmed_demo"
        value["events"].append({"type": "confirmed_demo", "at": timestamp})
        return value

    return store().change(uid, str(booking_id), apply)["payment"]


@router.get("/receipt")
def receipt(booking_id: UUID, uid: str = Depends(identity)):
    value = required(store().get(uid, str(booking_id)))
    if not value["payment"]:
        raise HTTPException(409, "No payment")
    return {
        "simulated": True,
        "notice": "Simulation sans valeur de billet",
        "reference": value["reference"],
        "payment": value["payment"],
        "status": value["status"],
    }
