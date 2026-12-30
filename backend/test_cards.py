import json
from uuid import uuid4

import httpx
import pytest
from fastapi.testclient import TestClient

from app.core.store import store
from app.features.flights.holds import BOOK, namespace, operator
from app.features.flights.travelport import AUTH, KEYS, Travelport
from app.features.flights.workbench import SESSION
from app.main import app


@pytest.fixture
def setup(monkeypatch):
    for key in KEYS:
        monkeypatch.setenv("TRAVELPORT_" + key.upper(), "dummy")
    monkeypatch.setenv("TRAVELPORT_TEST_TICKETING", "1")
    for brand, digit in [("VISA", "4"), ("MASTERCARD", "52")]:
        prefix = "TRAVELPORT_TEST_" + brand + "_"
        monkeypatch.setenv(prefix + "NUMBER", digit.ljust(16, "0"))
        monkeypatch.setenv(prefix + "HOLDER", "SYNTHETIC TEST")
        monkeypatch.setenv(prefix + "EXPIRY", "1299")
    key = str(uuid4())
    path = "/v1/flights/travelport/holds/" + key
    row = {
        "status": "held",
        "locator": "TEST01",
        "total": "12.30",
        "currency": "GBP",
        "id": key,
    }
    store().change(namespace("tester"), key, lambda _: row)
    events = []
    opts = {}

    def send(req):
        url = str(req.url)
        events.append(url)

        def ok(**data):
            return httpx.Response(200, json=data)

        if url == AUTH:
            return ok(access_token="sample", expires_in=300)
        if req.method == "DELETE":
            return httpx.Response(204)
        if url.endswith("/formofpayment"):
            detail = json.loads(req.content)["FormOfPaymentPaymentCard"]["PaymentCard"]
            assert (
                detail["CardCode"] == opts.get("code", "VI")
                and "SeriesCode" not in detail
            )
            return ok(FormOfPaymentResponse={"Identifier": {"value": "fid"}})
        if url.endswith("/payments"):
            p = json.loads(req.content)["Payment"]
            assert p["Amount"]["value"] == "12.30" and p["Amount"]["code"] == "GBP"
            assert p["OfferIdentifier"][0]["Identifier"]["value"] == "offer-id"
            assert p["FormOfPaymentIdentifier"]["Identifier"]["value"] == "fid"
            if opts.get("refusal"):
                return ok(PaymentResponse={"Result": {"Error": ["secret"]}})
            return ok(PaymentResponse={"Payment": {"Identifier": {"value": "pay-id"}}})
        if url == BOOK + "wb":
            if opts.get("lost"):
                raise httpx.ReadTimeout("secret")
            return ok(ReservationResponse={})
        assert url in [BOOK + "TEST01", SESSION + "/buildfromlocator?Locator=TEST01"]
        receipts = [{"Confirmation": {"Locator": {"source": "1G", "value": "TEST01"}}}]
        if (req.method == "GET" and not opts.get("missing")) or opts.get("paid"):
            receipts.append(
                {
                    "@type": "ReceiptPayment",
                    "OfferRef": ["o1"],
                    "Document": [{"@type": "DocumentTicket", "Number": "1" * 13}],
                }
            )
        offer = {
            "id": "o1",
            "ContentSource": "GDS",
            "Identifier": {"value": "offer-id"},
            "Price": {
                "TotalPrice": 13 if opts.get("changed") else 12.30,
                "CurrencyCode": {"value": "GBP"},
            },
        }
        return ok(
            ReservationResponse={
                "Identifier": {"value": "wb"},
                "Reservation": {
                    "Offer": [offer],
                    "Traveler": [{}],
                    "Receipt": receipts,
                },
            }
        )

    with (
        TestClient(app) as client,
        httpx.Client(transport=httpx.MockTransport(send)) as transport,
    ):
        app.state.travelport = Travelport(transport)
        app.dependency_overrides[operator] = lambda: "tester"
        data = {
            "request_id": str(uuid4()),
            "brand": "visa",
            "expected_total": "12.92",
            "currency": "GBP",
        }
        yield client, path, data, events, opts


@pytest.mark.parametrize("brand,code", [("visa", "VI"), ("mastercard", "CA")])
def test_ticket(setup, brand, code):
    client, path, data, events, opts = setup
    data["brand"] = brand
    opts["code"] = code
    for _ in range(2):
        result = client.post(path + "/card", json=data).json()
        assert result["total"] == "12.92" and result["mpepo_fee"] == "0.62"
        assert result["status"] == "ticketed_pp" and result["tickets"] == ["1" * 13]
    assert (
        client.post(
            path + "/card", json={**data, "request_id": str(uuid4())}
        ).status_code
        == 409
    )
    assert events.count(BOOK + "wb") == 1
    assert client.delete(path).json()["status"] == "ticketed_pp"
    record = str(store().get(namespace("tester"), path.split("/")[-1]))
    assert all(x not in record for x in ("SYNTHETIC", "1299", "00000000000000"))


@pytest.mark.parametrize("case", ["lost", "missing", "paid", "changed", "refusal"])
def test_uncertain(setup, case):
    client, path, data, events, opts = setup
    opts[case] = True
    result = client.post(path + "/card", json=data)
    assert result.status_code == 502 and "secret" not in result.text
    assert client.post(path + "/card", json=data).json()["status"] == "manual_review"
    assert events.count(BOOK + "wb") == int(case in ("lost", "missing"))
    assert (SESSION + "/wb" in events) == (case not in ("lost", "missing"))
    if case in ("paid", "changed"):
        assert not any(url.endswith("/formofpayment") for url in events)


def test_guards(setup, monkeypatch):
    client, path, data, events, _ = setup

    def post(**values):
        return client.post(path + "/card", json={**data, **values})

    assert post(expected_total="1").status_code == 409
    assert post(currency="USD").status_code == 409
    assert post(cvv="private").status_code == 422
    assert post(brand="mpesa").status_code == 422
    monkeypatch.delenv("TRAVELPORT_TEST_VISA_NUMBER")
    assert post().status_code == 503
    monkeypatch.delenv("TRAVELPORT_TEST_TICKETING")
    assert post().status_code == 403
    app.dependency_overrides.clear()
    assert post().status_code == 403
    assert not events


def test_parallel_checkout(setup):
    from concurrent.futures import ThreadPoolExecutor

    client, path, data, events, _ = setup

    def submit(_):
        return client.post(path + "/card", json=data).json()["status"]

    with ThreadPoolExecutor(max_workers=4) as pool:
        states = list(pool.map(submit, range(4)))
    assert "ticketed_pp" in states
    assert events.count(BOOK + "wb") == 1
    assert sum(url.endswith("/payments") for url in events) == 1


def test_office_issue_checks_customer_price_and_sends_net_only(setup, monkeypatch):
    from app.features.payments.pricing import breakdown
    from app.features.administration.operations import Issue, issue
    from fastapi import HTTPException
    from types import SimpleNamespace

    client, path, data, events, _ = setup
    uid = str(uuid4())
    key = path.split("/")[-1]
    source = store().get(namespace("tester"), key)
    store().change(
        namespace(uid), key, lambda _: dict(source, retail=breakdown("12.30", "GBP"))
    )
    user = {"role": "Direction", "id": "test-id", "email": "qa@example.invalid"}
    req = SimpleNamespace(app=app)
    wrong = Issue(client=uid, id=key, payment=dict(data, expected_total="12.30"))
    with pytest.raises(HTTPException) as error:
        issue(wrong, req, user)
    assert error.value.status_code == 409 and not events
    valid = Issue(client=uid, id=key, payment=data)
    with pytest.raises(HTTPException):
        issue(valid, req, dict(user, role="Assistance"))
    for _ in range(2):
        result = issue(valid, req, user)
        assert result["total"] == "12.92" and result["fee_state"] == "not_collected_pp"
    assert events.count(BOOK + "wb") == 1
