import httpx
import pytest
from fastapi.testclient import TestClient

from app.core.store import identity
from app.features.flights.holds import BOOK, operator
from app.features.flights.travelport import AUTH, KEYS, PRICE, SEARCH, Travelport
from app.features.flights.workbench import SESSION
from app.main import app
from test_travelport import sample, trip

base = "/v1/flights/travelport/"


@pytest.fixture
def api(monkeypatch):
    for key in KEYS[:-1]:
        monkeypatch.setenv("TRAVELPORT_" + key.upper(), "fake")
    monkeypatch.delenv("TRAVELPORT_ACCESS_GROUP", raising=False)
    monkeypatch.setenv("TRAVELPORT_PCC", "ZZZZ-1G")
    monkeypatch.setenv("TRAVELPORT_CHECK", "1")
    events = []
    options = {}

    def send(req):
        url = str(req.url)
        events.append((req.method, url))

        def ok(**data):
            return httpx.Response(200, json=data)

        if url == AUTH:
            return ok(access_token="test", expires_in=600)
        assert req.headers["TVP-PCC-CORE"] == "ZZZZ_1G"
        price = {"TotalPrice": 519.35, "CurrencyCode": {"value": "EUR"}}
        ident = {"Identifier": {"value": "session"}}
        code = {"Locator": {"value": "ZZ1234", "source": "1G"}}
        if url == SEARCH:
            data = sample()
            cat = data["CatalogProductOfferingsResponse"]["CatalogProductOfferings"]
            cat.update(ident)
            row = cat["CatalogProductOffering"][0]
            row["id"] = "o1"
            row["ProductBrandOptions"][0]["ProductBrandOffering"][0]["Product"] = [
                {"productRef": "p1"}
            ]
            return ok(**data)
        if url == PRICE:
            return ok(OfferListResponse={"OfferID": [{"Price": price}]})
        if url == SESSION:
            return ok(ReservationResponse={"Reservation": ident})
        if url.endswith("/travelers"):
            return ok(TravelerResponse={"Traveler": ident})
        if url.endswith("/buildfromcatalogproductofferings"):
            if options.get("error"):
                return ok(OfferListResponse={"Result": {"Error": ["private"]}})
            return ok(OfferListResponse={"OfferID": [ident]})
        if req.method == "DELETE":
            return httpx.Response(204 if not options.get("cleanup") else 200)
        if url.endswith("/receipts"):
            return ok(ReceiptListResponse={"ReceiptID": [{"Cancellation": code}]})
        if url == BOOK + "session" and options.get("timeout"):
            raise httpx.ReadTimeout("private")
        if options.get("changed"):
            price["TotalPrice"] = 600
        return ok(
            ReservationResponse={
                "Reservation": {
                    "Traveler": [{}, {}],
                    "Offer": [{"Price": price}],
                    "Receipt": [{"Confirmation": code}],
                }
            }
        )

    with (
        TestClient(app) as client,
        httpx.Client(transport=httpx.MockTransport(send)) as transport,
    ):
        app.state.travelport = Travelport(transport)
        offer = client.post(base + "search", json=trip.model_dump(mode="json")).json()[
            0
        ]
        data = {"offer_id": offer["offer_id"]}
        app.dependency_overrides[identity] = lambda: "other"
        assert client.post(base + "price", json=data).status_code == 404
        app.dependency_overrides.clear()
        quote = client.post(base + "price", json=data).json()
        assert not quote["changed"]
        yield client, {"email":"a@example.org","prefix":"243","phone":"810000000","passengers":[{"given":"Jane","surname":"Doe"},{"given":"John","surname":"Doe"}],"quote_id": quote["quote_id"]}, events, options


@pytest.mark.parametrize(
    "case,status", [("normal", 200), ("changed", 409), ("error", 502), ("cleanup", 502)]
)
def test_check(api, case, status):
    client, data, events, options = api
    options[case] = True
    assert client.post(base + "holds", json=data).status_code == 403
    result = client.post(base + "check", json=data)
    assert result.status_code == status and "private" not in result.text
    assert events[-1] == ("DELETE", SESSION + "/session")
    assert client.post(base + "check", json=data).status_code == 404


@pytest.mark.parametrize("timeout", [True, False])
def test_operator(api, timeout):
    client, data, events, options = api
    options["timeout"] = timeout
    app.dependency_overrides[operator] = lambda: "local-demo"
    url = base + "holds"
    path = url + "/" + data["quote_id"]
    assert client.post(url, json={**data, "passengers":data["passengers"][:1]}).status_code == 422
    assert client.post(url, json={**data, "phone":"abc"}).status_code == 422
    result = client.post(url, json=data)
    assert data["email"] not in result.text
    assert result.status_code == (502 if timeout else 200)
    assert client.post(url, json=data).json()["status"] == (
        "manual_review" if timeout else "held"
    )
    assert events.count(("POST", BOOK + "session")) == 1
    if not timeout:
        assert client.get(path).json()["locator"] == "ZZ1234"
        for _ in range(2):
            assert client.delete(path).json()["status"] == "cancelled"
        assert sum(url.endswith("/receipts") for _, url in events) == 1
    app.dependency_overrides[operator] = lambda: "other"
    assert client.get(path).status_code == 404


def test_no_commit_on_price_change(api):
    client, data, events, options = api
    options["changed"] = True
    app.dependency_overrides[operator] = lambda: "local-demo"
    assert client.post(base + "holds", json=data).status_code == 409
    assert events[-1] == ("DELETE", SESSION + "/session")
    assert ("POST", BOOK + "session") not in events
