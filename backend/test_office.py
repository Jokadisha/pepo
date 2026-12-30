import secrets
from urllib.parse import parse_qs, urlparse

import pyotp
import pytest
from app.core.store import store
from app.features.administration.auth import ALL, Invite, invite
from app.features.flights.holds import namespace
from app.mobile_pp import create
from cryptography.fernet import Fernet
from fastapi.testclient import TestClient


@pytest.fixture
def office(monkeypatch):
    gate = secrets.token_hex(32)
    monkeypatch.setenv("OFFICE_KEY", Fernet.generate_key().decode())
    monkeypatch.setenv("OFFICE_GATE", gate)
    with TestClient(
        create("a" * 32),
        base_url="http://testserver/v1/admin/",
        headers={"x-office-gate": gate},
    ) as c:
        yield c


def enroll(c, role="Direction"):
    email = "tester@example.org"
    first = invite(Invite(email=email, role=role), "setup")["temporary"]
    cred = {"email": email, "password": first}
    login = c.post("login", json=cred).json()
    assert login["setup"]
    ch = {"challenge": login["challenge"]}
    assert c.post("verify", json=dict(ch, code="123456")).status_code == 403
    assert c.post("change", json=dict(ch, password=first)).status_code == 422
    pw = secrets.token_urlsafe(24)
    uri = c.post("change", json=dict(ch, password=pw)).json()["uri"]
    secret = parse_qs(urlparse(uri).query)["secret"][0]
    data = dict(ch, code=pyotp.TOTP(secret).now())
    res = c.post("verify", json=data).json()
    assert c.post("verify", json=data).status_code == 401
    assert c.post("login", json=cred).status_code == 401
    assert not c.post("login", json={"email": email, "password": pw}).json()["setup"]
    c.headers["x-office-session"] = res["token"]


def test_access(office):
    assert office.get("me", headers={"x-office-gate": "bad"}).status_code == 403
    assert office.get("me").status_code == 401
    enroll(office, "Assistance")
    assert office.get("list/staff").status_code == 403
    assert office.get("list/finance").status_code == 403
    assert office.post(
        "notes/support",
        json={"title": "Suivi", "note": "Question", "category": "Haute"},
    ).is_success
    assert office.get("list/support").json()[0]["status"] == "Ouvert"
    assert office.post("logout").is_success
    assert office.get("me").status_code == 401


def test_management(office):
    enroll(office)
    for module in ALL:
        assert office.get("list/" + module).is_success
    assert "secret" not in office.get("list/staff").text
    assert office.post(
        "pricing",
        json={
            "title": "Vol",
            "currency": "USD",
            "fee": "2",
            "base": "120",
            "percent": "5",
        },
    ).is_success
    assert office.get("list/pricing").json()[0]["final"] == "128.00"
    store().change(
        namespace("xyz"),
        "abc",
        lambda _: {
            "id": "abc",
            "status": "held",
            "session": "redacted",
            "attempt": "redacted",
            "locator": "ABC123",
        },
    )
    assert "redacted" not in office.get("list/bookings").text
    assert office.get("list/dashboard").json()["count"] == 1
    assert office.post(
        "review/finance", json={"id": "abc", "status": "Rapproché", "note": "Vérifié"}
    ).is_success
    assert store().get(namespace("xyz"), "abc")["status"] == "held"
    assert (
        office.post("review/finance", json={"id": "abc", "status": "Payé"}).status_code
        == 422
    )


def test_news_settings(office):
    from app.features.accounts.private import issue

    enroll(office)
    assert office.post("settings", json={"id": "disabled"}).is_success
    assert not office.get("list/settings").json()["sales"]
    item = office.post(
        "notes/marketing",
        json={
            "title": "Publication",
            "category": "Découverte",
            "note": "Essai interne",
        },
    ).json()
    assert office.get("http://testserver/v1/account/news").status_code == 401
    mobile = {"x-mpepo-session": issue({"uid": "client"})["session"]}
    url = "http://testserver/v1/account/news"
    assert office.get(url, headers=mobile).json() == []
    assert office.post("review/marketing", json=dict(item, status="Publié")).is_success
    assert office.get(url, headers=mobile).json() == [
        {"title": "Publication", "note": "Essai interne", "category": "Découverte"}
    ]
    assert office.post("review/marketing", json=dict(item, status="Archivé")).is_success
    assert office.get(url, headers=mobile).json() == []
