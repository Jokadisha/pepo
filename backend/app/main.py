from contextlib import asynccontextmanager

import httpx
from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse

from app.core.store import Local, store
from app.features.accounts.routes import router as accounts
from app.features.bookings.routes import router as bookings
from app.features.flights.routes import router as flights
from app.features.flights.travelport import Travelport
from app.features.flights.travelport import router as travelport
from app.features.payments.routes import router as payments


@asynccontextmanager
async def lifespan(app):
    store()
    with httpx.Client(
        timeout=httpx.Timeout(15, connect=4), follow_redirects=False, trust_env=False
    ) as client:
        app.state.travelport = Travelport(client)
        yield


app = FastAPI(
    title="Mpepo • Simulation",
    version="0.2.0",
    lifespan=lifespan,
    description="Données fictives uniquement. Aucun débit ni émission de billet.",
)
for router in (accounts, flights, bookings, payments, travelport):
    app.include_router(router, prefix="/v1")


@app.exception_handler(RequestValidationError)
async def invalid(request: Request, error: RequestValidationError):
    return JSONResponse(
        status_code=422,
        content={
            "detail": [{"loc": e["loc"], "type": e["type"]} for e in error.errors()]
        },
    )


@app.middleware("http")
async def prevent_cache(request: Request, call_next):
    response = await call_next(request)
    response.headers["Cache-Control"] = "no-store"
    return response


@app.get("/health")
def health():
    return {
        "status": "ok",
        "simulated": True,
        "authentication": "local-demo" if isinstance(store(), Local) else "firebase",
    }
