from datetime import date, timedelta
from uuid import uuid4
import pytest
from fastapi.testclient import TestClient
from app.main import app

client = TestClient(app)
day = date.today() + timedelta(days=10)
trip = dict(origin="FIH", destination="FBM", adults=2, cabin="Economy",
            departure=str(day), inbound=str(day + timedelta(days=2)))


def test_booking():
    offers = client.post("/v1/flights/search", json=trip).json()
    assert offers[0]["total"] == 580
    payload = dict(trip=trip, slot=0, request_id=str(uuid4()))
    response = client.post("/v1/bookings", json=payload)
    assert response.json()["offer"] == offers[0]
    assert client.post("/v1/bookings", json=payload).json() == response.json()
    assert client.post("/v1/bookings", json=dict(payload, slot=1)).status_code == 409
    assert client.post("/v1/bookings", json=dict(payload, total=1)).status_code == 422


@pytest.mark.parametrize("change", [dict(destination="FIH"), dict(adults=0),
                                    dict(inbound=str(day)), dict(origin="XXX"),
                                    dict(departure="2020-01-01")])
def test_invalid(change):
    assert client.post("/v1/flights/search", json=trip | change).status_code == 422
