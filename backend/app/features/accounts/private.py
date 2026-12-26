"""Private VPS accounts. The operator key only authorizes device access."""
import hashlib
import secrets
from threading import BoundedSemaphore
from time import time
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, Field, SecretStr

from app.core.store import store

router = APIRouter(prefix="/v1/account")
workers = BoundedSemaphore(2)


class Credentials(BaseModel):
    email: str = Field(max_length=254, pattern=r"^[^@\s]+@[^@\s]+\.[^@\s]+$")
    password: SecretStr = Field(min_length=12, max_length=128)


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def authenticate(data, register):
    key = digest(data.email.casefold())
    now = int(time())

    def throttle(state):
        if not state or now >= state["until"]:
            state = {"until": now + 60, "count": 0}
        if state["count"] >= 8:
            raise HTTPException(429, "Veuillez patienter")
        return {**state, "count": state["count"] + 1}

    store().change("attempts", key, throttle)
    if not workers.acquire(blocking=False):
        raise HTTPException(429, "Veuillez patienter")
    try:
        account = store().get("accounts", key)
        salt = secrets.token_hex(16) if not account else account["salt"]
        verifier = hashlib.scrypt(data.password.get_secret_value().encode(),
                                  salt=bytes.fromhex(salt), n=32768, r=8, p=3,
                                  maxmem=64*1024*1024).hex()
    finally:
        workers.release()
    if register:
        def create(old):
            if old:
                raise HTTPException(409, "Adresse indisponible")
            return {"uid": str(uuid4()), "salt": salt, "verifier": verifier}
        account = store().change("accounts", key, create)
    elif not account or not secrets.compare_digest(account["verifier"], verifier):
        raise HTTPException(401, "Identifiants invalides")

    session = secrets.token_urlsafe(32)
    store().change("sessions", digest(session), lambda _: {
        "uid": account["uid"], "expires": now + 30 * 86400,
    })
    return {"session": session, "uid": account["uid"]}


def owner(request: Request):
    key = digest(request.headers.get("X-Mpepo-Session", ""))
    record = store().get("sessions", key)
    if not record or record["expires"] <= time():
        raise HTTPException(401, "Connexion requise")
    return record["uid"]


@router.post("/register")
def register(data: Credentials):
    return authenticate(data, True)


@router.post("/login")
def login(data: Credentials):
    return authenticate(data, False)


@router.get("/session")
def current(uid: str = Depends(owner)):
    return {"uid": uid}


@router.post("/logout")
def logout(request: Request, uid: str = Depends(owner)):
    store().change("sessions", digest(request.headers["X-Mpepo-Session"]),
                   lambda _: {"expires": 0})
    return {"ok": True}
