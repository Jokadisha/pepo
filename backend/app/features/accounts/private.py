"""Email-verified accounts and revocable sessions for the HTTPS service."""
import hashlib
import hmac
import secrets
from threading import BoundedSemaphore
from time import time
from uuid import uuid4

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, Field, SecretStr

from app.core.store import store
from app.features.accounts.mailer import send_code

router = APIRouter(prefix="/v1/account")
workers = BoundedSemaphore(2)
# Pending codes expire on process restart. The database never contains clear codes.
otp_key = secrets.token_bytes(32)


class Address(BaseModel):
    email: str = Field(max_length=254, pattern=r"^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$")


class Credentials(Address):
    password: SecretStr = Field(min_length=8, max_length=16)


class Registration(Credentials):
    referral: str | None = Field(default=None, pattern="^[A-F0-9]{16}$")


class Migration(Credentials):
    previous: SecretStr = Field(min_length=17, max_length=128)


class Verification(Address):
    challenge: str = Field(pattern=r"^[0-9a-f]{32}$")
    code: str = Field(pattern=r"^[0-9]{6}$")


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def proof(challenge, code):
    return hmac.digest(otp_key, (challenge + code).encode(), "sha256").hex()


def throttle(key, limit, seconds=60):
    now = int(time())

    def change(state):
        if not state or now >= state["until"]:
            state = {"until": now + seconds, "count": 0}
        if state["count"] >= limit:
            raise HTTPException(429, "Veuillez patienter")
        return {**state, "count": state["count"] + 1}

    store().change("attempts", key, change)


def password_hash(data, salt, previous=False):
    if not workers.acquire(blocking=False):
        raise HTTPException(429, "Veuillez patienter")
    try:
        secret = data.previous if previous else data.password
        return hashlib.scrypt(secret.get_secret_value().encode(),
                              salt=bytes.fromhex(salt), n=32768, r=8, p=3,
                              maxmem=64*1024*1024).hex()
    finally:
        workers.release()


def issue(account):
    if (store().get("office.blocks", account["uid"]) or {}).get("blocked"):
        raise HTTPException(403, "Compte suspendu")
    session = secrets.token_urlsafe(32)
    store().change("sessions", digest(session), lambda _: {
        "uid": account["uid"], "expires": int(time()) + 30 * 86400, "verified": True,
    })
    return {"session": session, "uid": account["uid"]}


def owner(request: Request):
    key = digest(request.headers.get("X-Mpepo-Session", ""))
    record = store().get("sessions", key)
    if not record or not record.get("verified") or record["expires"] <= time():
        raise HTTPException(401, "Connexion requise")
    if (store().get("office.blocks", record["uid"]) or {}).get("blocked"):
        raise HTTPException(403, "Compte suspendu")
    return record["uid"]


def start(data, key, account):
    throttle("smtp", 15)
    throttle("send:"+key, 1)
    throttle("hour:"+key, 5, 3600)
    challenge = secrets.token_hex(16)
    code = f"{secrets.randbelow(1000000):06d}"
    pending = {"challenge": challenge, "proof": proof(challenge, code),
               "expires": int(time()) + 300, "left": 5, "account": account}
    store().change("pending", key, lambda _: pending)
    try:
        send_code(data.email, code)
    except Exception:
        store().change("pending", key, lambda old: {} if old and old.get("challenge")==challenge else old)
        raise HTTPException(503, "Envoi impossible") from None
    return {"challenge": challenge}


@router.post("/register")
def register(data: Registration):
    from app.features.loyalty.program import sponsor
    key = digest(data.email.casefold())
    throttle("registration", 40)
    if store().get("accounts", key):
        raise HTTPException(409, "Adresse indisponible")
    salt = secrets.token_hex(16)
    return start(data, key, {"uid": str(uuid4()), "salt": salt, "sponsor":sponsor(data.referral),
                             "verifier": password_hash(data, salt)})


@router.post("/verify")
def verify(data: Verification):
    key = digest(data.email.casefold())
    throttle("verification", 120)
    def consume(row):
        if (not row or row.get("challenge") != data.challenge or
                row["expires"] <= time() or row["left"] <= 0):
            raise HTTPException(400, "Code invalide")
        if not secrets.compare_digest(row["proof"], proof(data.challenge, data.code)):
            return {**row, "left": row["left"] - 1}
        return {"accepted": True}

    pending = store().get("pending", key)
    if not store().change("pending", key, consume).get("accepted"):
        raise HTTPException(400, "Code invalide")

    def activate(old):
        account = pending["account"]
        if old and (old["uid"] != account["uid"] or old.get("verified")):
            raise HTTPException(409, "Adresse indisponible")
        if old is None:
            from app.features.loyalty.program import now
            account = {**account, "joined":now().isoformat()}
        return {**account, "verified": True}

    return issue(store().change("accounts", key, activate))


@router.post("/migrate")
def migrate(data: Migration):
    """Prove control of both the former password and mailbox before replacing it."""
    key = digest(data.email.casefold())
    throttle("login", 90)
    throttle(key, 8)
    old = store().get("accounts", key)
    verifier = password_hash(data, old["salt"] if old else secrets.token_hex(16), previous=True)
    if not old or old.get("verified") or not secrets.compare_digest(old["verifier"], verifier):
        raise HTTPException(401, "Identifiants invalides")
    salt = secrets.token_hex(16)
    return start(data, key, {"uid": old["uid"], "salt": salt,
                             "verifier": password_hash(data, salt)})


@router.post("/login")
def login(data: Credentials):
    key = digest(data.email.casefold())
    throttle("login", 90)
    throttle(key, 8)
    account = store().get("accounts", key)
    verifier = password_hash(data, account["salt"] if account else secrets.token_hex(16))
    if not account or not secrets.compare_digest(account["verifier"], verifier):
        raise HTTPException(401, "Identifiants invalides")
    if not account.get("verified"):
        return start(data, key, account)
    return issue(account)


@router.get("/session")
def current(uid: str = Depends(owner)):
    return {"uid": uid}


@router.post("/logout")
def logout(request: Request, uid: str = Depends(owner)):
    store().change("sessions", digest(request.headers["X-Mpepo-Session"]),
                   lambda _: {"expires": 0})
    return {"ok": True}
