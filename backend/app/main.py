import ssl
from contextlib import asynccontextmanager

import httpx
from fastapi import FastAPI, Request
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse

from app.core.store import Local, store
from app.features.accounts.routes import router as accounts
from app.features.bookings.routes import router as bookings
from app.features.flights.holds import router as holds
from app.features.flights.routes import router as flights
from app.features.flights.travelport import Travelport
from app.features.flights.travelport import router as travelport
from app.features.flights.workbench import router as workbench
from app.features.payments.routes import router as payments
from app.features.payments.travelport import router as cards


@asynccontextmanager
async def lifespan(app):
    store()
    with httpx.Client(
        verify=ssl.create_default_context(),
        timeout=httpx.Timeout(35, connect=8),
        follow_redirects=False,
        trust_env=False,
    ) as client:
        app.state.travelport = Travelport(client)
        yield


app = FastAPI(
    title="Mpepo • Simulation",
    version="0.4.0",
    lifespan=lifespan,
    description="Travelport en préproduction. Émission de test réservée aux opérateurs habilités.",
)
for router in (
    accounts,
    flights,
    bookings,
    payments,
    travelport,
    workbench,
    holds,
    cards,
):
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
