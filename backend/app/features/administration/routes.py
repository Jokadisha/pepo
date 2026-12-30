"""Back office for the shared Travelport PP SQLite instance."""

import json
import sqlite3
from collections import Counter
from contextlib import closing
from decimal import Decimal
from pathlib import Path
from time import time
from uuid import UUID, uuid4

from fastapi import Request
from pydantic import BaseModel, Field

from app.core.store import store
from app.features.flights import holds, travelport
from app.features.flights.workbench import CheckRequest
from app.features.payments.pricing import breakdown

from .auth import (
    PERMISSIONS,
    STAFF,
    Invite,
    audit,
    digest,
    invite,
    require,
    router,
    throttle,
)
from .operations import enabled, supervision, totals
from app.features.loyalty import program


def access(user, module):
    require(module in PERMISSIONS[user["role"]])


def documents(name, prefix=False):
    op = "GLOB" if prefix else "="
    with closing(sqlite3.connect(store().path)) as db:
        for owner, key, raw in db.execute(
            f"SELECT owner,id,data FROM docs WHERE owner {op} ? ORDER BY rowid DESC",
            (name + "*" if prefix else name,),
        ):
            yield owner, key, json.loads(raw)


def records(module):
    return [v for _, _, v in documents("office." + module)]


def clients():
    blocked = {k for _, k, v in documents("office.blocks") if v["blocked"]}
    return [
        {"id": v["uid"], "status": "Suspendu" if v["uid"] in blocked else "Actif"}
        for _, _, v in documents("accounts")
        if v.get("verified")
    ]


def bookings(finance=False):
    prefix = holds.namespace("")
    return [
        dict(holds.public(row), reward=row.get("reward") if finance else None, client=owner[len(prefix) :], id=key)
        for owner, key, row in documents(prefix, True)
    ]


@router.get("/list/{module}")
def listing(module: str, request: Request, user=STAFF):
    access(user, module)
    if module == "dashboard":
        items = bookings()
        stats = Counter(b["status"] for b in items)
        routes = Counter()
        for b in items:
            legs = b.get("outbound")
            if legs:
                routes[legs[0]["origin"] + " → " + legs[-1]["destination"]] += 1
        return {
            "count": len(items),
            "fees": totals(items) if user["role"] in ("Direction", "Finance") else {},
            "clients": len(clients()),
            "stats": stats,
            "routes": routes.most_common(6),
            "support": sum(t["status"] != "Résolu" for t in records("support")),
        }
    if module == "customers":
        ledger = program.snapshot()
        at = program.now()
        return [dict(c,**program.wallet(ledger[c["id"]],at)) for c in clients()]
    if module == "staff":
        return [
            {k: u[k] for k in ("id", "email", "role", "active")}
            | {
                "status": (
                    "Suspendu"
                    if not u["active"]
                    else "MFA actif"
                    if u.get("secret")
                    else "Expiré"
                    if u["until"] < time()
                    else "Invité"
                )
            }
            for u in records("staff")
        ]
    if module == "settings":
        config = Path("/run/config")
        return {
            "sales": sales_enabled(),
            "services": {
                **supervision(request),
                "SQLite": "Connectée",
                "Travelport": "Préproduction",
                "SMTP": "Configuré"
                if (config / "smtp.json").is_file()
                else "Configuration absente",
                "TLS": "Certificat présent"
                if (config / "server.crt").is_file()
                else "À vérifier",
            },
            "audit": records("audit")[:100],
        }
    if module == "bookings":
        return bookings()
    if module in ("finance", "tickets"):
        result = []
        for b in bookings(module == "finance"):
            if not b.get("locator"):
                continue
            item = {
                k: b.get(k)
                for k in (
                    "id",
                    "client",
                    "locator",
                    "total",
                    "currency",
                    "status",
                    "mpepo_fee",
                    "supplier_total",
                    "fee_state",
                    "issued_at",
                    "redemption",
                    "reward",
                )
            }
            if module == "tickets":
                item["tickets"] = b.get("tickets", [])
            item["canIssue"] = (
                enabled() and user["role"] == "Direction" and bool(b.get("mpepo_fee"))
            )
            item["case"] = store().get("office.aftercare", b["id"])
            item["review"] = store().get("office." + module, b["id"])
            result.append(item)
        return result
    return records(module)


@router.post("/invite")
def create(data: Invite, user=STAFF):
    access(user, "staff")
    return invite(data, user["email"])


class Target(BaseModel):
    id: str = Field(min_length=1, max_length=64)


@router.post("/toggle/{module}")
def toggle(module: str, data: Target, user=STAFF):
    access(user, module)
    key = data.id
    if module == "staff":
        require(key != user["id"])

        def toggle_staff(old):
            require(old, 404)
            return dict(old, active=not old["active"], version=str(uuid4()))

        active = store().change("office.staff", key, toggle_staff)["active"]
    else:
        require(module == "customers" and any(c["id"] == key for c in clients()), 404)
        active = not store().change(
            "office.blocks",
            key,
            lambda old: {"blocked": not (old or {}).get("blocked", False)},
        )["blocked"]
        if not active:
            for _, sid, s in list(documents("sessions")):
                if s.get("uid") == key:
                    store().change("sessions", sid, lambda _: {"expires": 0})
    audit(user["email"], module + (" réactivé" if active else " suspendu"), key)
    return {"ok": True}


class Lookup(BaseModel):
    email: str = Field(max_length=254)


@router.post("/lookup")
def lookup(data: Lookup, user=STAFF):
    access(user, "customers")
    row = store().get("accounts", digest(data.email.casefold()))
    require(row and row.get("verified"), 404, "Client introuvable")
    audit(user["email"], "Recherche client", row["uid"])
    return {"id": row["uid"]}


class Note(BaseModel):
    title: str = Field(min_length=2, max_length=100)
    note: str = Field(min_length=2, max_length=800)
    category: str


WORK = {
    "support": ["Ouvert", "En traitement", "Résolu"],
    "marketing": ["Brouillon", "Publié", "Archivé"],
    "pricing": ["Brouillon", "Validé", "Archivé"],
    "tickets": ["À contrôler", "Examiné"],
    "finance": ["À rapprocher", "Écart constaté", "Rapproché"],
}


def add(module, data, user):
    key = str(uuid4())
    store().change(
        "office." + module,
        key,
        lambda _: dict(
            data, id=key, status=WORK[module][0], actor=user["email"], at=int(time())
        ),
    )
    audit(user["email"], "Création " + module, key)
    return {"id": key}


@router.post("/notes/{module}")
def note(module: str, data: Note, user=STAFF):
    access(user, module)
    require(module in ("support", "marketing"), 404)
    require(
        data.category
        in (
            ["Normale", "Haute", "Urgente"]
            if module == "support"
            else ["Promotion", "Découverte", "Fidélité"]
        ),
        422,
    )
    return add(module, data.model_dump(), user)


class Rule(BaseModel):
    title: str = Field(min_length=2, max_length=100)
    currency: str = Field(pattern="^[A-Z]{3}$")
    model_config = {"extra": "forbid"}
    base: Decimal = Field(gt=0, le=10000000, decimal_places=4)


@router.post("/pricing")
def pricing(data: Rule, user=STAFF):
    access(user, "pricing")
    split = breakdown(data.base, data.currency)
    return add(
        "pricing",
        {
            **data.model_dump(mode="json"),
            "percent": "5",
            "fee": split["mpepo_fee"],
            "final": split["total"],
        },
        user,
    )


class Update(Target):
    status: str
    note: str = Field(max_length=500, default="")


@router.post("/review/{module}")
def review(module: str, data: Update, user=STAFF):
    access(user, module)
    require(data.status in WORK.get(module, []), 422)
    linked = module in ("finance", "tickets")
    if linked:
        require(any(b["id"] == data.id and b.get("locator") for b in bookings()), 404)
        require(data.note.strip(), 422, "Indiquez une référence ou un commentaire")

    def save(old):
        require(old or linked, 404)
        return {
            **(old or {}),
            "status": data.status,
            "actor": user["email"],
            "comment": data.note,
            "at": int(time()),
        }

    store().change("office." + module, data.id, save)
    audit(user["email"], module + " • " + data.status, data.id)
    return {"ok": True}


def customer(user, uid):
    access(user, "bookings")
    require(any(c["id"] == str(uid) and c["status"] == "Actif" for c in clients()), 404)
    throttle("office-flights-" + user["id"], 25)
    return str(uid)


@router.post("/flights/{uid}/search")
def search(uid: UUID, data: travelport.Search, request: Request, user=STAFF):
    return travelport.search(data, request, customer(user, uid))


@router.post("/flights/{uid}/price")
def price(uid: UUID, data: travelport.PriceRequest, request: Request, user=STAFF):
    return travelport.price(data, request, customer(user, uid))


@router.post("/flights/{uid}/hold")
def hold(uid: UUID, data: CheckRequest, request: Request, user=STAFF):
    require(sales_enabled(), 403, "Réservations administratives suspendues")
    client = customer(user, uid)
    audit(user["email"], "Demande de réservation PP", str(data.quote_id))
    return holds.hold(data, request, client)


@router.post("/flights/{uid}/{key}/{action}")
def control(uid: UUID, key: UUID, action: str, request: Request, user=STAFF):
    access(user, "bookings")
    require(action in ("confirm", "cancel"), 404)
    row = store().get(holds.namespace(str(uid)), str(key))
    require(row and row["status"] == "held", 409, "Dossier non disponible")
    audit(user["email"], "Travelport PP " + action, str(key))
    return (holds.cancel if action == "cancel" else holds.retrieve)(
        key, request, str(uid)
    )


@router.post("/settings")
def configure(data: Target, user=STAFF):
    access(user, "settings")
    require(data.id in ("enabled", "disabled"), 422)
    store().change(
        "office.config", "sales", lambda _: {"enabled": data.id == "enabled"}
    )
    audit(user["email"], "Réservations du personnel", data.id)
    return {"ok": True}


def sales_enabled():
    return (store().get("office.config", "sales") or {}).get("enabled", True)


class Settlement(BaseModel):
    model_config = {"extra": "forbid"}
    client: UUID
    id: UUID
    net: Decimal = Field(ge=0,decimal_places=2,max_digits=12)
    discounted: bool = Field(strict=True)
    low: bool = Field(strict=True)


@router.post("/loyalty")
def validate_margin(data:Settlement,user=STAFF):
    access(user,"finance")
    result=program.settle(str(data.client),str(data.id),int(data.net*100),data.discounted,data.low,user["email"])
    audit(user["email"],"Marge fidélité validée",str(data.id))
    return result


@router.get("/loyalty")
def cost(user=STAFF):
    access(user,"finance")
    return program.report(program.snapshot(),program.now())
