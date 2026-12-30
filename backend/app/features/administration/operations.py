"""Travelport PP operations. External decisions never impersonate provider receipts."""

import os
from decimal import Decimal
from time import time
from typing import Literal
from uuid import UUID

from fastapi import Request
from pydantic import BaseModel, Field

from app.core.store import store
from app.features.flights.holds import namespace
from app.features.payments.travelport import CardPayment, pay

from .auth import STAFF, audit, require, router, throttle


class Dossier(BaseModel):
    model_config = {"extra": "forbid"}
    client: UUID
    id: UUID


class Issue(Dossier):
    payment: CardPayment


def enabled():
    return os.getenv("TRAVELPORT_TEST_TICKETING") == "1"


@router.post("/issue")
def issue(data: Issue, request: Request, user=STAFF):
    require(user["role"] == "Direction" and enabled(), 403, "Émission PP non habilitée")
    throttle("issue-" + user["id"], 5)
    row = store().get(namespace(str(data.client)), str(data.id))
    require(row and row.get("retail"), 409, "Recréez un devis avec les frais Mpepo")
    require(not (store().get("office.blocks", str(data.client)) or {}).get("blocked"))
    audit(user["email"], "Demande émission PP", str(data.id))
    result = pay(data.id, data.payment, request, str(data.client))
    audit(user["email"], result["status"], str(data.id))
    return result


class Case(Dossier):
    kind: Literal["Remboursement", "Réémission"]
    stage: Literal["Demande", "Approuvé", "Refusé", "Justificatif reçu"]
    reference: str = Field(min_length=3, max_length=90, pattern="^[^\\r\\n]+$")


@router.post("/case")
def workflow(data: Case, user=STAFF):
    require(
        user["role"]
        in (
            ("Direction", "Finance")
            if data.kind == "Remboursement"
            else ("Direction", "Opérations")
        )
    )
    row = store().get(namespace(str(data.client)), str(data.id))
    require(
        row and row.get("status") == "ticketed_pp" and row.get("tickets"),
        409,
        "Aucun billet confirmé",
    )
    key = str(data.id)

    def transition(old):
        if data.stage == "Demande":
            require(not old or old["stage"] == "Refusé", 409)
        else:
            require(old and old["kind"] == data.kind, 409)
            if data.stage == "Justificatif reçu":
                require(old["stage"] == "Approuvé", 409)
            else:
                require(old["stage"] == "Demande", 409)
                require(
                    user["id"] != old["maker"],
                    403,
                    "Validation par un autre agent requise",
                )
        event = {
            "stage": data.stage,
            "actor": user["email"],
            "at": int(time()),
            "reference": data.reference,
        }
        return {
            "kind": data.kind,
            "stage": data.stage,
            "maker": user["id"] if data.stage == "Demande" else old["maker"],
            "events": [*(old or {}).get("events", []), event],
        }

    store().change("office.aftercare", key, transition)
    audit(user["email"], data.kind + " • " + data.stage, key)
    return {"ok": True}


def loyalty(rows):
    # Virtual PP ledger, one point per unique ticket, no cash value.
    issued = {
        number
        for r in rows
        if r.get("status") == "ticketed_pp"
        for number in r.get("tickets", [])
    }
    return len(issued)


def totals(items):
    result = {}
    for row in items:
        if row.get("status") != "ticketed_pp" or not row.get("mpepo_fee"):
            continue
        cur = row["currency"]
        result[cur] = str(Decimal(result.get(cur, "0")) + Decimal(row["mpepo_fee"]))
    return result


def push_enabled():
    return os.getenv("MPEPO_FCM_PP") == "1"


def send_news():
    from firebase_admin import get_app, initialize_app, messaging

    try:
        app = get_app("mpepo-news")
    except ValueError:
        app = initialize_app(name="mpepo-news")
    message = messaging.Message(
        topic="mpepo_pp_news",
        notification=messaging.Notification(
            title="Mpepo",
            body="Une nouvelle actualité est disponible dans l’application.",
        ),
    )
    messaging.send(message, app=app)


@router.post("/push/{campaign}")
def broadcast(campaign: UUID, user=STAFF):
    require(user["role"] in ("Direction", "Marketing"))
    require(push_enabled(), 503, "Notifications PP non configurées")
    throttle("office-push", 3, 3600)
    key = str(campaign)

    def claim(old):
        require(
            old and old.get("status") == "Publié" and not old.get("push"),
            409,
            "Campagne indisponible ou déjà envoyée",
        )
        return dict(old, push="En cours")

    store().change("office.marketing", key, claim)
    try:
        send_news()
    except Exception:
        store().change(
            "office.marketing", key, lambda old: dict(old, push="À vérifier")
        )
        audit(user["email"], "Envoi push incertain", key)
        require(False, 502, "Statut incertain, vérifier Firebase")
    store().change(
        "office.marketing", key, lambda old: dict(old, push="Accepté par FCM")
    )
    audit(user["email"], "Notification publique PP", key)
    return {"ok": True}


def supervision(request):
    from datetime import datetime, timezone
    from pathlib import Path
    from shutil import disk_usage
    from time import monotonic

    from cryptography import x509

    path = Path(store().path)
    provider = request.app.state.travelport
    cert = Path("/run/config/server.crt")
    try:
        expiry = x509.load_pem_x509_certificate(cert.read_bytes()).not_valid_after_utc
        remaining = str((expiry - datetime.now(timezone.utc)).days) + " j"
    except (OSError, ValueError):
        remaining = "À vérifier"
    return {
        "Base SQLite": f"{path.stat().st_size / 1048576:.2f} Mio",
        "Disque disponible": f"{disk_usage(path).free / 1073741824:.1f} Gio",
        "Certificat TLS": remaining,
        "Appels Air sur 60 s": str(sum(t > monotonic() - 60 for t in provider.calls)),
        "OAuth en cache": "Valide localement"
        if provider.token and provider.expiry > monotonic()
        else "À renouveler",
        "Push PP": "Activé" if push_enabled() else "Désactivé",
        "Émission PP": "Activée" if enabled() else "Désactivée",
    }
