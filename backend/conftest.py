import pytest

from app.core.store import store
from app.main import app


@pytest.fixture(autouse=True)
def sandbox(tmp_path, monkeypatch):
    monkeypatch.setenv("MPEPO_STORE", "local")
    monkeypatch.setenv("MPEPO_DB", str(tmp_path / "demo.db"))
    store.cache_clear()
    yield
    app.dependency_overrides.clear()
    store.cache_clear()
