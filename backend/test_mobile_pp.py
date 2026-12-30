from uuid import uuid4
import pytest
from app.features.accounts import private

from fastapi.testclient import TestClient

from app.mobile_pp import create, PREFIX
from app.core.store import store
from app.features.flights.holds import namespace


mailbox = {}


@pytest.fixture(autouse=True)
def mail(monkeypatch):
    mailbox.clear()
    monkeypatch.setattr(private, "send_code", mailbox.__setitem__)


def account(client, name="first"):
    data = {"email": name+"@example.org", "password": "random-pass-123"}
    response = client.post("/v1/account/register", json=data).json()
    assert "session" not in response
    response = client.post("/v1/account/verify", json={
        **response, "email":data["email"], "code":mailbox[data["email"]]}).json()
    client.headers["X-Mpepo-Session"] = response["session"]
    return response["uid"]


def test_mobile_scope():
    token = "x"*40
    with TestClient(create(token)) as client:
        for path in ("/health", PREFIX+"/holds"):
            assert client.get(path).status_code == 401
        assert client.post(PREFIX+"/search",json={}).status_code==401
        client.headers["Authorization"] = "Bearer "+token
        assert client.get("/health").json()["environment"]=="travelport_pp"
        del client.headers["Authorization"]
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
        data = {"email":"first@example.org", "password":"random-pass-123"}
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
        assert price["changed"] and Decimal(price["total"]) == Decimal("283.50") and price["supplier_total"] == "270"
        assert ("POST", BOOK+"wb") not in calls
        path = PREFIX + "/holds"
        for _ in range(2):
            result = client.post(path, json={"email":"a@example.org","prefix":"243","phone":"810000000","passengers":[{"given":"Jane","surname":"Doe"}],"quote_id":price["quote_id"]}).json()
            assert result["mpepo_fee"] == "13.50" and result["total"] == price["total"]
            assert result["locator"] == "PP1234" and result["status"] == "held"
        assert calls.count(("POST", BOOK+"wb")) == 1
        assert client.get(path).json()[0]["outbound"] == original["outbound"]
        assert client.get(path + "/" + price["quote_id"]).json()["locator"] == "PP1234"
        assert client.delete(path + "/" + price["quote_id"]).json()["status"] == "cancelled"
        assert [e["status"] for e in client.get(path).json()[0]["events"]] == ["held","cancelled"]


@pytest.mark.parametrize("size,status", [(7,422),(8,200),(16,200),(17,422)])
def test_password_limits_and_otp(size, status):
    with TestClient(create("s"*32)) as client:
        data = {"email":"name@example.org", "password":"x"*size}
        res = client.post("/v1/account/register", json=data)
        assert res.status_code == status
        if status == 422:
            assert not mailbox
            return
        code = mailbox[data["email"]]
        assert set(res.json()) == {"challenge"} and len(code)==6
        assert client.post("/v1/account/login", json=data).status_code == 401
        body = {**res.json(), "email":data["email"], "code":code}
        assert client.post("/v1/account/register", json=data).status_code == 429
        assert client.post("/v1/account/verify", json=body).status_code == 200
        assert client.post("/v1/account/verify", json=body).status_code == 400
        assert client.post("/v1/account/login", json=data).status_code == 200


def test_expiry_and_attempts(monkeypatch):
    clock = [10000]
    monkeypatch.setattr(private, "time", lambda:clock[0])
    with TestClient(create("s"*32)) as client:
        data = {"email":"name@example.org", "password":"abcdefgh"}
        for expired in [False,True]:
            res = client.post("/v1/account/register", json=data)
            code = mailbox[data["email"]]
            body = {**res.json(), "email":data["email"], "code":code}
            if expired:
                clock[0] += 301
            else:
                wrong = dict(body, code=f"{(int(code)+1)%1000000:06d}")
                for _ in range(5):
                    assert client.post("/v1/account/verify", json=wrong).status_code == 400
            assert client.post("/v1/account/verify", json=body).status_code == 400
            clock[0] += 61


def test_no_mail_no_account(monkeypatch):
    def unavailable(*args):
        raise OSError("private error")
    monkeypatch.setattr(private, "send_code", unavailable)
    with TestClient(create("s"*32)) as client:
        data = {"email":"name@example.org", "password":"abcdefgh"}
        res = client.post("/v1/account/register", json=data)
        assert res.status_code == 503 and 'private error' not in res.text
        assert client.post("/v1/account/login", json=data).status_code == 401


def test_migrate_preserves_identity():
    email = "old@example.org"
    data = {"email":email, "previous":"old-long-password-1234", "password":"Newpassword1"}
    verifier = private.password_hash(private.Migration(**data), "ab"*16, previous=True)
    key = private.digest(email)
    store().change("accounts",key,lambda _:{"uid":"existing","salt":"ab"*16,"verifier":verifier})
    with TestClient(create("s"*32)) as client:
        assert client.post("/v1/account/migrate",json=dict(data,previous="wrong-long-password")).status_code==401
        challenge = client.post("/v1/account/migrate",json=data).json()
        assert store().get("accounts",key)["verifier"] == verifier
        result = client.post("/v1/account/verify",json={**challenge,"email":email,"code":mailbox[email]})
        assert result.json()["uid"]=="existing"
        assert client.post("/v1/account/login",json={"email":email,"password":data["password"]}).json()["uid"]=="existing"


def test_smtp_message(tmp_path, monkeypatch):
    from app.features.accounts import mailer
    config = tmp_path / "mail.json"
    config.write_text('{"sender":"account@example.org"}')
    monkeypatch.setattr(mailer,"CONFIG",config)
    sent = []
    monkeypatch.setattr(mailer,"submit",lambda settings,message:sent.append(message))
    mailer.send_code("reader@example.org","001234")
    assert sent[0]["To"] == "reader@example.org"
    assert sent[0]["From"] == "account@example.org"
    assert "001234" in sent[0].get_content()


def test_referral_after_verification():
    with TestClient(create("x"*40)) as c:
        account(c)
        before=c.get("/v1/account/points").json()
        assert before["points"]==100
        data=dict(email="new@example.org",password="random-pass-123",referral=before["referral"])
        pending=c.post("/v1/account/register",json=data).json()
        assert c.get("/v1/account/points").json()["points"]==100
        proof=dict(pending,email=data["email"],code=mailbox[data["email"]])
        assert c.post("/v1/account/verify",json=proof).status_code==200
        assert c.post("/v1/account/verify",json=proof).status_code>=400
        assert c.get("/v1/account/points").json()["points"]==300
