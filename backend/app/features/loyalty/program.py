"""USD PP loyalty. Amounts are integer cents, one point is one cent."""

from collections import defaultdict
from contextlib import closing, contextmanager
from datetime import datetime
from decimal import Decimal, ROUND_HALF_UP
from hashlib import sha256
import json
import sqlite3
from zoneinfo import ZoneInfo

from fastapi import HTTPException

from app.core.store import store
from app.features.flights.holds import namespace

ZONE = ZoneInfo("Africa/Kinshasa")


def now():
    return datetime.now(ZONE)


def anniversary(t, years):
    try:
        return t.replace(year=t.year + years)
    except ValueError:
        return t.replace(year=t.year + years, day=28)


def dollars(cents):
    return f"{Decimal(cents) / 100:.2f}"


def code(uid):
    return sha256(("referral-v1:" + uid).encode()).hexdigest()[:16].upper()


def tier(cents):
    if cents >= 60000:
        return "Or", 4
    if cents >= 20000:
        return "Argent", 3
    return "Bronze", 2


def award(net, level_base, rate, low):
    # Whole points, nearest integer, half up. Apply the cap after all factors.
    _, twice = tier(level_base)
    return min(1000, (net * rate * twice * (2 if low else 1) + 100) // 200)


def wallet(events, at, cutoff=None):
    balance = margin = 0
    expiry = None
    for e in sorted(events, key=lambda r: r["at"]):
        t = e["at"]
        if t > at:
            continue
        if expiry and t >= expiry:
            balance = 0
        if anniversary(t, 1) > at:
            margin += e.get("net", 0)
        if e["points"] > 0:
            expiry = anniversary(t, 1)
        if not cutoff or t <= cutoff or e["points"] < 0:
            balance = max(0, balance + e["points"])
    if expiry and expiry <= at:
        balance = 0
    name, twice = tier(margin)
    return dict(
        points=balance,
        credit=dollars(balance),
        tier=name,
        multiplier=twice / 2,
        margin=dollars(margin),
        expires=expiry.isoformat() if balance and expiry else None,
    )


def period(events, start, end):
    rows = [r for r in events if start <= r["at"] < end]
    net = sum(r.get("net", 0) for r in rows)
    cost = sum(max(0, r["points"]) for r in rows)
    return dict(
        month=start.strftime("%Y-%m"),
        margin=dollars(net),
        cost=dollars(cost),
        ratio=str(
            (Decimal(cost) * 100 / net).quantize(Decimal(".01"), rounding=ROUND_HALF_UP)
        )
        if net
        else None,
        over=net > 0 and cost * 100 > 15 * net,
    )


def report(ledger, at):
    start = at.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    last = start.replace(
        year=start.year - int(start.month == 1), month=start.month - 1 or 12
    )
    end = start.replace(
        year=start.year + int(start.month == 12), month=start.month % 12 + 1
    )
    events = [e for group in ledger.values() for e in group if e["at"] <= at]
    previous = period(events, last, start)
    outstanding = sum(wallet(group, at)["points"] for group in ledger.values())
    return dict(
        rate=8 if previous["over"] else 10,
        previous=previous,
        current=period(events, start, end),
        outstanding=outstanding,
        credit=dollars(outstanding),
        estimates=[dollars((outstanding * n + 5) // 10) for n in (6, 7, 8)],
    )


@contextmanager
def transaction(write=False):
    with closing(sqlite3.connect(store().path, timeout=10)) as db, db:
        db.execute("BEGIN IMMEDIATE" if write else "BEGIN")
        yield db


def accounts(db):
    for (raw,) in db.execute("SELECT data FROM docs WHERE owner='accounts'"):
        row = json.loads(raw)
        if row.get("verified"):
            yield row


def sponsor(referral):
    if not referral:
        return None
    with transaction() as db:
        for a in accounts(db):
            if code(a["uid"]) == referral:
                return a["uid"]
    raise HTTPException(422, "Code de parrainage inconnu")


def ledger_for(db):
    ledger = defaultdict(list)
    for a in accounts(db):
        if a.get("joined"):
            joined = datetime.fromisoformat(a["joined"])
            ledger[a["uid"]].append(dict(at=joined, points=100))
            if a.get("sponsor") and a["sponsor"] != a["uid"]:
                ledger[a["sponsor"]].append(dict(at=joined, points=200))
    prefix = namespace("")
    for owner, raw in db.execute(
        "SELECT owner,data FROM docs WHERE owner GLOB ?", (prefix + "*",)
    ):
        uid = owner[len(prefix) :]
        row = json.loads(raw)
        if row.get("redemption") and row["status"] != "cancelled":
            debit = row["redemption"]
            ledger[uid].append(
                dict(at=datetime.fromisoformat(debit["at"]), points=-debit["points"])
            )
        if row.get("reward") and row["status"] == "ticketed_pp":
            reward = row["reward"]
            ledger[uid].append(
                dict(
                    at=datetime.fromisoformat(reward["at"]),
                    points=reward["points"],
                    net=reward["net"],
                )
            )
    return ledger


def snapshot():
    with transaction() as db:
        return ledger_for(db)


def booking(db, uid, key, status):
    result = db.execute(
        "SELECT data FROM docs WHERE owner=? AND id=?", (namespace(uid), key)
    ).fetchone()
    if not result:
        raise HTTPException(404, "Dossier introuvable")
    row = json.loads(result[0])
    if (
        row.get("status") != status
        or row.get("currency") != "USD"
        or not row.get("retail")
    ):
        raise HTTPException(409, "Dossier non éligible")
    return row


def save(db, uid, key, row):
    db.execute(
        "UPDATE docs SET data=? WHERE owner=? AND id=?",
        (json.dumps(row), namespace(uid), key),
    )


def settle(uid, key, net, discounted, low, actor):
    with transaction(True) as db:
        row = booking(db, uid, key, "ticketed_pp")
        if not row.get("tickets") or row.get("reward"):
            raise HTTPException(409, "Dossier sans billet ou déjà comptabilisé")
        limit = int(Decimal(row["retail"]["mpepo_fee"]) * 100)
        if not 0 <= net <= limit or discounted and net:
            raise HTTPException(422, "Marge hors limites ou promotion déjà remisée")
        at = now()
        ledger = ledger_for(db)
        rate = report(ledger, at)["rate"]
        base = int(Decimal(wallet(ledger[uid], at)["margin"]) * 100)
        row["reward"] = dict(
            at=at.isoformat(),
            net=net,
            actor=actor,
            rate=rate,
            tier=tier(base)[0],
            points=award(net, base, rate, low),
            low=low,
            discounted=discounted,
        )
        save(db, uid, key, row)
        return row["reward"]


def redeem(uid, key, points):
    with transaction(True) as db:
        row = booking(db, uid, key, "held")
        if row.get("redemption"):
            if points == row["redemption"]["points"]:
                return row["redemption"]
            raise HTTPException(409, "Crédit déjà appliqué")
        at = now()
        created = next(
            (
                datetime.fromisoformat(e["at"]).astimezone(ZONE)
                for e in row.get("events", [])
                if e["status"] == "held"
            ),
            None,
        )
        if not created:
            raise HTTPException(409, "Date du dossier manquante")
        events = ledger_for(db)[uid]
        # Only points already earned before this booking, less all other debits.
        eligible = wallet(events, at, created)["points"]
        total = int(Decimal(row["retail"]["total"]) * 100)
        if not 0 < points <= min(total, eligible, wallet(events, at)["points"]):
            raise HTTPException(
                409, "Crédit insuffisant ou non utilisable pour ce dossier"
            )
        row["redemption"] = dict(
            points=points,
            at=at.isoformat(),
            credit=dollars(points),
            due=dollars(total - points),
        )
        save(db, uid, key, row)
        return row["redemption"]
