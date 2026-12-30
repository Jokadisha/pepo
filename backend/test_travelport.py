import json
from concurrent.futures import ThreadPoolExecutor
from datetime import date, timedelta
from urllib.parse import parse_qs

import httpx
import pytest
from fastapi.testclient import TestClient

from app.features.flights.travelport import (
    AUTH,
    KEYS,
    SEARCH,
    Search,
    Travelport,
    payload,
)
from app.main import app

start = date.today() + timedelta(days=10)
trip = Search(
    origin="FIH", destination="FBM", adults=2, cabin="Business", departure=start
)
url = "/v1/flights/travelport/search"


@pytest.fixture
def configured(monkeypatch):
    for key in KEYS:
        monkeypatch.setenv("TRAVELPORT_" + key.upper(), "dummy-" + key)


def sample(both=False, code="j1"):
    rows = []
    flights = []
    for i in range(1, 3 if both else 2):
        origin, destination = ("FIH", "FBM") if i == 1 else ("FBM", "FIH")
        day = str(start + timedelta(days=i - 1))
        flights.append(
            dict(
                id=str(i),
                carrier="XX",
                number=i,
                Departure=dict(location=origin, date=day, time="09:30:00"),
                Arrival=dict(location=destination, date=day, time="12:00:00"),
            )
        )
        price = dict(TotalPrice=519.35, CurrencyCode=dict(value="EUR"))
        offer = dict(
            BestCombinablePrice=price, CombinabilityCode=["j1" if i == 1 else code]
        )
        rows.append(
            dict(
                sequence=i,
                ProductBrandOptions=[
                    dict(flightRefs=[str(i)], ProductBrandOffering=[offer])
                ],
            )
        )
    return dict(
        CatalogProductOfferingsResponse=dict(
            CatalogProductOfferings=dict(CatalogProductOffering=rows),
            ReferenceList=[dict(Flight=flights)],
        )
    )


def test_missing(monkeypatch):
    monkeypatch.delenv("TRAVELPORT_CLIENT_SECRET", raising=False)
    with TestClient(app) as client:
        assert client.post(url, json=trip.model_dump(mode="json")).status_code == 503


def test_concurrent(configured):
    auth = []

    def send(req):
        if req.url == AUTH:
            auth.append(1)
            assert parse_qs(req.content.decode())["grant_type"] == ["password"]
            return httpx.Response(
                200, json={"access_token": "test-only", "expires_in": 3600}
            )
        assert req.url == SEARCH
        assert req.headers["Authorization"] == "Bearer test-only"
        assert req.headers["XAUTH_TRAVELPORT_ACCESSGROUP"] == "dummy-access_group"
        assert json.loads(req.content) == payload(trip)
        return httpx.Response(200, json=sample())

    with httpx.Client(transport=httpx.MockTransport(send)) as client:
        provider = Travelport(client)
        with ThreadPoolExecutor(4) as pool:
            results = list(pool.map(provider.search, [trip] * 5))
        assert len(auth) == 1
        assert results[0][0]["outbound"][0]["flight"] == "XX1"
        assert not results[0][0]["bookable"]


@pytest.mark.parametrize(
    "case,expected",
    [
        ("round", 200),
        ("incompatible", 502),
        ("malformed", 502),
        ("error", 502),
        ("timeout", 504),
        ("quota", 503),
        ("unauthorized", 502),
        ("empty", 200),
    ],
)
def test_api(configured, case, expected):
    calls = []
    q = trip.model_copy(update={"inbound": start + timedelta(days=1)})

    def send(req):
        calls.append(str(req.url))
        if req.url == AUTH:
            return httpx.Response(
                200, json={"access_token": "secret-marker", "expires_in": 100}
            )
        body = json.loads(req.content)["CatalogProductOfferingsQueryRequest"][
            "CatalogProductOfferingsRequest"
        ]
        assert body["SearchCriteriaFlight"][1]["From"]["value"] == "FBM"
        assert body["PassengerCriteria"][0]["number"] == 2
        assert len(calls) <= 4
        if len(calls) == 2 or case == "unauthorized":
            return httpx.Response(401)
        if case == "timeout":
            raise httpx.ReadTimeout("secret-marker")
        if case == "quota":
            return httpx.Response(429)
        if case == "malformed":
            return httpx.Response(200, text="secret-marker")
        if case == "error":
            return httpx.Response(
                200,
                json={
                    "CatalogProductOfferingsResponse": {
                        "Result": {"Error": ["secret-marker"]}
                    }
                },
            )
        response = sample(True, "j2" if case == "incompatible" else "j1")
        if case == "empty":
            response["CatalogProductOfferingsResponse"]["CatalogProductOfferings"][
                "CatalogProductOffering"
            ] = []
        return httpx.Response(200, json=response)

    with (
        TestClient(app) as api,
        httpx.Client(transport=httpx.MockTransport(send)) as client,
    ):
        app.state.travelport = Travelport(client)
        res = api.post(url, json=q.model_dump(mode="json"))
        assert res.status_code == expected
        assert "secret-marker" not in res.text
        assert calls == [AUTH, SEARCH, AUTH, SEARCH]
        if case == "round":
            offer = res.json()[0]
            assert offer["currency"] == "EUR" and offer["supplier_total"] == "519.35" and offer["total"] == "545.32"
            assert offer["inbound"][0]["origin"] == "FBM"
        if case == "empty":
            assert res.json() == []


def test_product_reference():
    from app.features.flights.travelport import offers

    data = sample()
    root = data["CatalogProductOfferingsResponse"]
    option = root["CatalogProductOfferings"]["CatalogProductOffering"][0][
        "ProductBrandOptions"
    ][0]
    del option["flightRefs"]
    option["ProductBrandOffering"][0]["Product"] = [{"productRef": "p1"}]
    root["ReferenceList"].append(
        {"Product": [{"id": "p1", "FlightSegment": [{"Flight": {"FlightRef": "1"}}]}]}
    )
    assert offers(data, trip)[0]["outbound"][0]["destination"] == "FBM"
