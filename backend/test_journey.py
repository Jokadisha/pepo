from concurrent.futures import ThreadPoolExecutor
from datetime import date, timedelta
from uuid import uuid4

from fastapi.testclient import TestClient

from app.core.store import identity, store
from app.features.bookings import routes
from app.main import app

client = TestClient(app)
trip = dict(
    origin="FIH",
    destination="FBM",
    adults=1,
    cabin="Economy",
    departure=str(date.today() + timedelta(days=20)),
)
itinerary = dict(trip=trip, slot=0, services=["lounge", "assistance"])
manifest = {"passengers": [{"given_name": "Demo", "family_name": "Test"}]}


def reserve():
    key = str(uuid4())
    result = client.post(
        "/v1/bookings", json=dict(itinerary, request_id=key, expected_total=215)
    )
    assert result.status_code == 200, result.text
    return "/v1/bookings/" + key


def pay():
    return dict(
        request_id=str(uuid4()), expected_total=215, currency="USD", method="mpesa"
    )


def test_journey():
    assert client.get("/v1/airports?q=kIn").json()[0]["code"] == "FIH"
    assert client.post("/v1/flights/quote", json=itinerary).json()["total"] == 215
    path = reserve()
    url = path + "/payments/simulate"
    payment = pay()
    assert client.post(url, json=payment).status_code == 409
    assert client.put(path + "/passengers", json=manifest).status_code == 200
    assert client.post(url, json=dict(payment, expected_total=1)).status_code == 409
    result = client.post(url, json=payment)
    assert result.json()["status"] == "paid_demo"
    assert client.post(url, json=payment).json() == result.json()
    assert client.put(path + "/passengers", json=manifest).status_code == 409
    assert client.get(path + "/receipt").json()["status"] == "confirmed_demo"
    cancelled = client.post(path + "/cancel").json()
    assert cancelled["payment"]["status"] == "refunded_demo"
    assert client.post(path + "/cancel").json() == cancelled
    assert client.post(url, json=pay()).status_code == 409


def test_race():
    path = reserve()
    client.put(path + "/passengers", json=manifest)
    with ThreadPoolExecutor(max_workers=4) as pool:
        codes = list(
            pool.map(
                lambda _: (
                    client.post(path + "/payments/simulate", json=pay()).status_code
                ),
                range(4),
            )
        )
    assert sorted(codes) == [200, 409, 409, 409]


def test_expiry(monkeypatch):
    path = reserve()
    client.put(path + "/passengers", json=manifest)
    expiry = client.get(path).json()["expires_at"]
    monkeypatch.setattr(routes, "now", lambda: expiry)
    assert client.get(path).json()["status"] == "expired"
    assert client.post(path + "/payments/simulate", json=pay()).status_code == 409


def test_ownership():
    path = reserve()
    assert client.put("/v1/me", json={"display_name": "Demo"}).status_code == 200
    store.cache_clear()
    assert client.get(path).status_code == 200
    app.dependency_overrides[identity] = lambda: "another"
    assert client.get("/v1/me").json()["profile"] is None
    assert not client.get("/v1/bookings").json()["items"]
    assert client.get(path).status_code == 404
    assert client.post(path + "/cancel").status_code == 404
    assert client.post(path + "/payments/simulate", json=pay()).status_code == 404


def test_page():
    paths = {reserve(), reserve(), reserve()}
    first = client.get("/v1/bookings?limit=2").json()
    second = client.get("/v1/bookings?after=" + first["next"]).json()
    assert not second["next"]
    assert {
        "/v1/bookings/" + b["id"] for b in first["items"] + second["items"]
    } == paths


def test_invalid():
    for changes in [
        {"slot": True},
        {"services": ["lounge", "lounge"]},
        {"expected_total": 5},
    ]:
        data = dict(itinerary, request_id=str(uuid4()))
        assert client.post("/v1/bookings", json=data | changes).status_code in (
            409,
            422,
        )
    assert (
        client.get("/v1/me", headers={"Authorization": "Bearer test"}).status_code
        == 401
    )


def test_firebase_auth(monkeypatch):
    from firebase_admin import auth

    from app.core import store as module

    monkeypatch.setattr(module, "store", lambda: object())
    assert client.get("/v1/me").status_code == 401

    def reject(token, check_revoked):
        assert check_revoked
        raise auth.InvalidIdTokenError("bad")

    monkeypatch.setattr(auth, "verify_id_token", reject)
    assert (
        client.get("/v1/me", headers={"Authorization": "Bearer bad"}).status_code == 401
    )


def test_schema():
    assert "/v1/bookings" in client.get("/openapi.json").json()["paths"]


def test_rewards_and_inbox():
    path = reserve()
    client.put(path + "/passengers", json=manifest)
    client.post(path + "/payments/simulate", json=pay())
    assert client.get("/v1/me/rewards").json()["points"] == 215
    client.post(path + "/cancel")
    assert client.get("/v1/me/rewards").json()["points"] == 0
    events = client.get("/v1/me/notifications").json()["items"]
    assert {e["type"] for e in events} == {"created", "confirmed_demo", "cancelled"}
    assert "passengers" not in str(events)


def test_firebase_emulator(monkeypatch):
    import os

    import pytest

    if os.getenv("FIRESTORE_EMULATOR_HOST") != "127.0.0.1:8080":
        pytest.skip("Local Firestore emulator required")
    from firebase_admin import delete_app

    monkeypatch.setenv("GOOGLE_CLOUD_PROJECT", "demo-mpepo")
    monkeypatch.setenv("MPEPO_STORE", "firebase")
    owner = str(uuid4())
    app.dependency_overrides[identity] = lambda: owner
    db = store()
    try:
        path = reserve()
        client.put(path + "/passengers", json=manifest)
        assert client.post(path + "/payments/simulate", json=pay()).status_code == 200
        assert client.get("/v1/me/rewards").json()["points"] == 215
        assert len(client.get("/v1/bookings").json()["items"]) == 1
        assert client.post(path + "/cancel").status_code == 200
    finally:
        delete_app(db.app)
