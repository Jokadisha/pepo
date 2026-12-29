import pytest

from app.core.store import store
from app.main import app
from app.features.accounts.routes import rewards
from app.features.flights.routes import search
from app.features.bookings.routes import router as bookings
from app.features.payments.routes import router as payments

# Legacy fixtures are only reachable inside the test process.
app.post("/v1/flights/search")(search)
app.get("/v1/me/rewards")(rewards)
app.include_router(bookings, prefix="/v1")
app.include_router(payments, prefix="/v1")


@pytest.fixture(autouse=True)
def sandbox(tmp_path, monkeypatch):
    monkeypatch.setenv("MPEPO_STORE", "local")
    monkeypatch.setenv("MPEPO_DB", str(tmp_path / "demo.db"))
    store.cache_clear()
    yield
    app.dependency_overrides.clear()
    store.cache_clear()
