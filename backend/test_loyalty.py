from concurrent.futures import ThreadPoolExecutor
from datetime import datetime, timedelta
from uuid import uuid4
import pytest
from fastapi import HTTPException
from app.core.store import store
from app.features.loyalty import program as p
from app.features.flights.holds import namespace, public
from app.features.payments.pricing import breakdown


@pytest.mark.parametrize(
    "base,expected", [(0, 100), (19999, 100), (20000, 150), (59999, 150), (60000, 200)]
)
def test_levels(base, expected):
    assert p.award(1000, base, 10, False) == expected
    assert p.award(1000, base, 10, True) == expected * 2
    assert p.award(50000, base, 10, True) == 1000
    assert p.award(5, 0, 10, False) == 1


def test_expiry():
    t = datetime(2024, 2, 29, tzinfo=p.ZONE)
    events = [
        dict(at=t, net=60000, points=1000),
        dict(at=t + timedelta(days=30), points=200),
        dict(at=t + timedelta(days=31), points=-70),
    ]
    at = datetime(2025, 2, 28, tzinfo=p.ZONE)
    assert p.wallet(events, at)["tier"] == "Bronze"
    assert p.wallet(events, at)["points"] == 1130
    assert p.wallet(events, datetime(2025, 3, 30, tzinfo=p.ZONE))["points"] == 0


def test_rate():
    at = datetime(2027, 1, 1, tzinfo=p.ZONE)
    events = [dict(at=at - timedelta(seconds=1), net=1000, points=150)]
    assert p.report({"u": events}, at)["rate"] == 10
    events.append(dict(at=events[0]["at"], points=100))
    r = p.report({"u": events}, at)
    assert r["rate"] == 8 and r["estimates"] == ["1.50", "1.75", "2.00"]
    assert p.report({"u": events}, at.replace(month=2))["rate"] == 10


def test_once_and_redeem():
    uid = str(uuid4())
    owner = namespace(uid)

    def insert(key, status):
        store().change(
            owner,
            key,
            lambda _: dict(
                id=key,
                status=status,
                currency="USD",
                tickets=["A", "B"],
                retail=breakdown("250", "USD"),
                total="250",
                events=[dict(status=status, at=p.now().isoformat())],
            ),
        )

    insert("old", "held")
    insert("a", "ticketed_pp")
    for net, promo in [(1251, False), (500, True)]:
        with pytest.raises(HTTPException):
            p.settle(uid, "a", net, promo, False, "actor")

    def issue(_):
        try:
            return p.settle(uid, "a", 1250, False, True, "actor")["points"]
        except HTTPException as e:
            return e.status_code

    with ThreadPoolExecutor(2) as pool:
        assert sorted(pool.map(issue, range(2))) == [250, 409]
    assert "reward" not in public(store().get(owner, "a"))
    with pytest.raises(HTTPException):
        p.redeem(uid, "old", 1)
    insert("b", "held")
    insert("c", "held")
    with pytest.raises(HTTPException):
        p.redeem("other", "b", 1)
    assert p.redeem(uid, "b", 200)["due"] == "260.50"
    assert p.redeem(uid, "b", 200)["due"] == "260.50"
    with pytest.raises(HTTPException):
        p.redeem(uid, "c", 51)
    store().change(owner, "b", lambda r: dict(r, status="cancelled"))
    assert p.redeem(uid, "c", 250)["credit"] == "2.50"
    assert p.wallet(p.snapshot()[uid], p.now())["points"] == 0
