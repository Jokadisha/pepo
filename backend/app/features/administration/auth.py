"""Private personnel accounts. No shared password or mobile bearer fallback."""

import os
import secrets
import sys
from time import time, time_ns
from uuid import uuid4

import pyotp
from cryptography.fernet import Fernet
from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, Field, SecretStr

from app.core.store import store
from app.features.accounts.private import digest, password_hash, throttle

ALL = [
    "dashboard",
    "bookings",
    "tickets",
    "customers",
    "finance",
    "pricing",
    "staff",
    "support",
    "marketing",
    "settings",
]
PERMISSIONS = {
    "Direction": ALL,
    "Opérations": ALL[:4] + ["support"],
    "Finance": ["dashboard", "finance", "pricing"],
    "Assistance": ["dashboard", "customers", "support"],
    "Marketing": ["dashboard", "marketing"],
}


def require(condition, code=403, message="Accès refusé"):
    if not condition:
        raise HTTPException(code, message)


def gateway(request: Request):
    key = os.environ["OFFICE_GATE"]
    require(
        len(key) >= 40
        and secrets.compare_digest(
            request.headers.get("x-office-gate", "").encode(), key.encode()
        )
    )


router = APIRouter(prefix="/v1/admin", dependencies=[Depends(gateway)])


def cipher():
    return Fernet(os.environ["OFFICE_KEY"].encode())


def audit(actor, action, target=""):
    store().change(
        "office.audit",
        str(time_ns()),
        lambda _: {
            "at": int(time()),
            "actor": actor,
            "action": action,
            "target": target,
        },
    )


class Login(BaseModel):
    email: str = Field(
        max_length=160, pattern=r"^[a-zA-Z0-9._+-]+@[a-zA-Z0-9.-]+\.[a-zA-Z]{2,}$"
    )
    password: SecretStr = Field(min_length=1, max_length=128)


class Invite(BaseModel):
    email: str
    role: str


def password(data):
    salt = secrets.token_hex(16)
    return {"salt": salt, "hash": password_hash(data, salt)}


def invite(data, actor):
    require(data.role in PERMISSIONS, 422)
    temp = secrets.token_urlsafe(20)
    credentials = Login(email=data.email.lower(), password=temp)
    key = digest(credentials.email)
    record = dict(
        id=key,
        email=credentials.email,
        role=data.role,
        active=True,
        until=int(time()) + 86400,
        version=str(uuid4()),
        **password(credentials),
    )

    def create(old):
        require(
            not old
            or (old["active"] and "secret" not in old and old["until"] < time()),
            409,
            "Compte déjà créé",
        )
        return record

    store().change("office.staff", key, create)
    audit(actor, "Invitation", key)
    return {"temporary": temp}


def account(key, version=None):
    user = store().get("office.staff", key)
    require(
        user and user["active"] and (not version or user["version"] == version),
        401,
        "Authentification requise",
    )
    return user


def session_key(request):
    return digest(request.headers.get("x-office-session", ""))


def staff(request: Request):
    s = store().get("office.sessions", session_key(request))
    require(s and s["until"] > time(), 401, "Session expirée")
    return account(s["id"], s["version"])


STAFF = Depends(staff)


@router.post("/login")
def login(data: Login):
    key = digest(data.email.lower())
    throttle("office-login", 50)
    throttle("office-auth-" + key, 6, 300)
    user = store().get("office.staff", key)
    result = password_hash(data, user["salt"] if user else secrets.token_hex(16))
    if (
        not user
        or not user["active"]
        or not secrets.compare_digest(user["hash"], result)
    ):
        audit("Connexion", "Refus", key)
        raise HTTPException(401, "Identifiants invalides")
    setup = "secret" not in user
    require(not setup or user["until"] > time(), 401, "Invitation expirée")
    challenge = secrets.token_urlsafe(32)
    store().change(
        "office.pending",
        digest(challenge),
        lambda _: {
            "id": key,
            "version": user["version"],
            "until": min(time() + 300, user["until"]) if setup else time() + 300,
        },
    )
    return {"challenge": challenge, "setup": setup}


class Step(BaseModel):
    challenge: str = Field(min_length=40, max_length=64)


class Change(Step):
    password: SecretStr = Field(min_length=15, max_length=128)


class Code(Step):
    code: str = Field(pattern=r"^[0-9]{6}$")


def pending(data):
    row = store().get("office.pending", digest(data.challenge))
    require(row and row["until"] > time(), 401, "Recommencez la connexion")
    return row, account(row["id"], row["version"])


@router.post("/change")
def change(data: Change):
    row, user = pending(data)
    require("secret" not in user and "new" not in row)
    require(
        password_hash(data, user["salt"]) != user["hash"],
        422,
        "Choisissez un autre mot de passe",
    )
    secret = pyotp.random_base32()
    new = dict(secret=cipher().encrypt(secret.encode()).decode(), **password(data))

    def save(old):
        require(old == row, 409)
        return dict(row, new=new)

    store().change("office.pending", digest(data.challenge), save)
    return {
        "uri": pyotp.TOTP(secret).provisioning_uri(user["email"], issuer_name="Mpepo")
    }


@router.post("/verify")
def verify(data: Code):
    row, user = pending(data)
    key = row["id"]
    throttle("office-code-" + key, 6, 300)
    update = row.get("new", {})
    require("secret" in user or update)
    otp = pyotp.TOTP(cipher().decrypt((update or user)["secret"].encode()).decode())
    now = int(time())
    if not otp.verify(data.code, for_time=now):
        audit(user["email"], "Code refusé")
        raise HTTPException(401, "Code incorrect ou expiré")

    recovery = (
        [secrets.token_hex(12) for _ in range(6)]
        if update or "recovery" not in user
        else []
    )
    if recovery:
        update["recovery"] = [digest(v) for v in recovery]

    def activate(current):
        require(
            current == user and current.get("last", -1) < now // 30,
            409,
            "Attendez le prochain code",
        )
        return {**current, **update, "last": now // 30, "version": str(uuid4())}

    active = store().change("office.staff", key, activate)
    store().change("office.pending", digest(data.challenge), lambda _: {})
    token = secrets.token_urlsafe(32)
    store().change(
        "office.sessions",
        digest(token),
        lambda _: {"id": key, "version": active["version"], "until": now + 8 * 3600},
    )
    audit(user["email"], "Connexion MFA")
    return {"token": token, "recovery": recovery}


@router.post("/logout")
def logout(request: Request):
    store().change("office.sessions", session_key(request), lambda _: {})
    return {"ok": True}


@router.get("/me")
def me(user=STAFF):
    return {
        "email": user["email"],
        "role": user["role"],
        "modules": PERMISSIONS[user["role"]],
    }


if __name__ == "__main__":
    os.umask(0o077)
    cipher()
    if (
        not sys.stdout.isatty()
        or not os.getenv("MPEPO_DB")
        or store().page("office.staff", "", 1)
    ):
        sys.exit("Terminal privé et base sans personnel requis")
    print(
        invite(Invite(email=sys.argv[1], role="Direction"), "Initialisation")[
            "temporary"
        ]
    )


class Recovery(Step):
    recovery: str = Field(pattern="^[a-f0-9]{24}$")


@router.post("/recover")
def recover(data: Recovery):
    """Password challenge plus one-time recovery code permits TOTP replacement only."""
    row, user = pending(data)
    key = row["id"]
    throttle("office-code-" + key, 6, 300)
    require("secret" in user and "new" not in row)
    require(
        any(
            secrets.compare_digest(digest(data.recovery), h)
            for h in user.get("recovery", [])
        ),
        403,
    )
    secret = pyotp.random_base32()

    def consume(old):
        require(old == user, 409)
        return dict(
            old,
            version=str(uuid4()),
            recovery=[v for v in old["recovery"] if v != digest(data.recovery)],
        )

    updated = store().change("office.staff", key, consume)
    store().change(
        "office.pending",
        digest(data.challenge),
        lambda _: dict(
            row,
            version=updated["version"],
            new={"secret": cipher().encrypt(secret.encode()).decode()},
        ),
    )
    audit(user["email"], "Réinitialisation MFA")
    return {
        "uri": pyotp.TOTP(secret).provisioning_uri(user["email"], issuer_name="Mpepo")
    }
