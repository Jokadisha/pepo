"""Account-scoped HTTPS sandbox. Only GDS search, price and unpaid holds."""
import json
import os
import secrets
from pathlib import Path

import uvicorn
from uuid import UUID
from pydantic import BaseModel, Field
from app.features.loyalty import program
from fastapi.exceptions import RequestValidationError
from fastapi import Depends, FastAPI, HTTPException, Request
from fastapi.responses import JSONResponse

from app.core.store import identity, store
from app.features.flights import holds, travelport
from app.main import lifespan
from app.features.accounts.private import owner, router

PREFIX = "/v1/flights/travelport"


class Redemption(BaseModel):
    booking: UUID
    points: int = Field(strict=True,ge=1)


def create(token: str):
    if len(token) < 32 or not token.isascii():
        raise ValueError("Invalid operator key")
    api = FastAPI(lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)

    @api.exception_handler(RequestValidationError)
    async def invalid_request(request, error):
        return JSONResponse({"detail": "Saisie invalide"}, status_code=422)

    @api.get(PREFIX + "/capabilities")
    def capabilities():
        return {"manual_passengers": True, "accounts": True, "email_otp": True}

    @api.middleware("http")
    async def guard(request: Request, call_next):
        credential = request.headers.get("authorization", "").encode()
        if request.url.path in ("/health", PREFIX + "/capabilities") and not secrets.compare_digest(credential, b"Bearer " + token.encode()):
            return JSONResponse({"detail": "Accès refusé"}, status_code=401)
        if request.method == "POST":
            length = request.headers.get("content-length", "")
            if not length.isdecimal() or len(length)>5 or int(length)>8192 or request.headers.get("transfer-encoding"):
                return JSONResponse({"detail": "Taille invalide"}, status_code=413)
        response = await call_next(request)
        response.headers["Cache-Control"] = "no-store"
        return response

    api.include_router(router)
    if os.environ.get("OFFICE_GATE") and os.environ.get("OFFICE_KEY"):
        from app.features.administration.routes import router as office, records
        api.include_router(office)

        @api.get("/v1/account/news")
        def news(uid: str = Depends(owner)):
            return [
                {k: r[k] for k in ("title", "category", "note")}
                for r in records("marketing") if r.get("status") == "Publié"
            ][:5]

    api.dependency_overrides[identity] = owner
    api.dependency_overrides[holds.operator] = owner
    api.include_router(travelport.router, prefix="/v1")
    api.include_router(holds.router, prefix="/v1")

    @api.get(PREFIX + "/holds")
    def history(uid: str = Depends(owner)):
        return [holds.public(row) for row in store().page(holds.namespace(uid), "", 500)]

    @api.get("/v1/account/points")
    def balance(uid: str = Depends(owner)):
        return dict(program.wallet(program.snapshot()[uid],program.now()),referral=program.code(uid))

    @api.post("/v1/account/redeem")
    def use_credit(data: Redemption, uid: str = Depends(owner)):
        return program.redeem(uid,str(data.booking),data.points)

    @api.get("/health")
    def health():
        return {"status":"ok","environment":"travelport_pp"}

    return api


if __name__ == "__main__":
    os.umask(0o077)
    config = Path("/run/config")
    if (config / "office.key").exists() and (config / "office.gate").exists():
        for part in ("gate", "key"):
            os.environ["OFFICE_" + part.upper()] = (config / ("office." + part)).read_text().strip()
        from app.features.administration.config import configure_pp
        configure_pp(config)
    creds = json.loads(Path("/run/travelport.json").read_text())
    for key in ("CLIENT_ID", "CLIENT_SECRET", "USERNAME", "PASSWORD", "PCC"):
        os.environ["TRAVELPORT_"+key] = creds[key]
    os.environ["MPEPO_STORE"] = "local"
    os.environ["MPEPO_DB"] = "/data/holds.db"
    uvicorn.run(create((config/"operator").read_text().strip()), uds="/socket/api.sock",
                ssl_keyfile=str(config/"server.key"), ssl_certfile=str(config/"server.crt"),
                access_log=False, proxy_headers=False, limit_concurrency=24, timeout_keep_alive=5)
