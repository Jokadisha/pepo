from uuid import uuid4

from fastapi.testclient import TestClient

from app.mobile_pp import create, PREFIX
from app.core.store import store
from app.features.flights.holds import namespace


def account(client, name="first"):
    data = {"email": name+"@example.org", "password": "random-password-123"}
    response = client.post("/v1/account/register", json=data).json()
    client.headers["X-Mpepo-Session"] = response["session"]
    return response["uid"]


def test_mobile_scope():
    token = "x"*40
    with TestClient(create(token)) as client:
        for path in ("/health", PREFIX+"/holds", PREFIX+"/search"):
            assert client.get(path).status_code == 401
        client.headers["Authorization"] = "Bearer "+token
        assert client.get("/health").json()["environment"]=="travelport_pp"
        assert client.get(PREFIX+"/holds").status_code == 401
        uid = account(client)
        for path in ("/docs","/v1/bookings",PREFIX+"/check",PREFIX+"/holds/"+str(uuid4())+"/card"):
            assert client.post(path,json={}).status_code==404
        assert client.post(PREFIX+"/holds",json={"quote_id":str(uuid4())}).status_code==422
        assert client.post(PREFIX+"/search",json={"q":"x"*9000}).status_code==413
        store().change(namespace(uid),"q",lambda _:{"id":"q","session":"hidden","attempt":"hidden"})
        assert client.get(PREFIX+"/holds").json()==[{"id":"q"}]
        account(client, "second")
        assert client.get(PREFIX+"/holds").json()==[]
        assert client.post("/v1/account/logout").status_code==200
        assert client.get(PREFIX+"/holds").status_code==401
        data = {"email":"first@example.org", "password":"random-password-123"}
        assert client.post("/v1/account/register",json=data).status_code==409
        assert client.post("/v1/account/login",json=dict(data,password="wrong-password")).status_code==401
        assert client.post("/v1/account/login",json=data).json()["uid"]==uid


def test_pnr_flow(monkeypatch):
    from decimal import Decimal
    from app.features.flights.holds import BOOK
    from app.features.flights.workbench import SESSION

    token = "a" * 32
    calls = []
    ident = {"Identifier": {"value": "wb"}}
    offer = {"Price": {"CurrencyCode": {"value": "USD"}, "TotalPrice": 270}}
    receipt = {"Locator": {"source": "1G", "value": "PP1234"}}

    def upstream(url, body, method="POST"):
        calls.append((method, url))
        if url == SESSION:
            return {"ReservationResponse": {"Reservation": ident}}
        if url.endswith("/travelers"):
            assert body["Traveler"]["PersonName"]["Surname"] == "DOE"
            return {"TravelerResponse": {"Traveler": ident}}
        if url.endswith("/buildfromcatalogproductofferings"):
            return {"OfferListResponse": {"OfferID": [{**ident, **offer}]}}
        if url.endswith("/receipts"):
            return {"ReceiptListResponse": {"ReceiptID": [{"Cancellation": receipt}]}}
        return {"ReservationResponse": {"Reservation": {
            "Traveler": [{}], "Offer": [offer], "Receipt": [{"Confirmation": receipt}]
        }}}

    api = create(token)
    with TestClient(api, headers={"Authorization": "Bearer " + token}) as client:
        provider = api.state.travelport
        monkeypatch.setattr(provider, "request", upstream)
        original = {"currency": "USD", "total": "260", "outbound": [{"flight":"XX1"}], "inbound":[]}
        key = provider.remember(account(client), "offer", (("catalog", [("o", "p")]), original, 1))
        price = client.post(PREFIX + "/price", json={"offer_id":key}).json()
        assert price["changed"] and Decimal(price["total"]) == 270
        assert ("POST", BOOK+"wb") not in calls
        path = PREFIX + "/holds"
        for _ in range(2):
            result = client.post(path, json={"email":"a@example.org","prefix":"243","phone":"810000000","passengers":[{"given":"Jane","surname":"Doe"}],"quote_id":price["quote_id"]}).json()
            assert result["locator"] == "PP1234" and result["status"] == "held"
        assert calls.count(("POST", BOOK+"wb")) == 1
        assert client.get(path).json()[0]["outbound"] == original["outbound"]
        assert client.get(path + "/" + price["quote_id"]).json()["locator"] == "PP1234"
        assert client.delete(path + "/" + price["quote_id"]).json()["status"] == "cancelled"
        assert [e["status"] for e in client.get(path).json()[0]["events"]] == ["held","cancelled"]
