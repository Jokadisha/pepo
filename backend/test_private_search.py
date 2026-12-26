import subprocess
import sys

def test_private_routes_in_separate_process(tmp_path, monkeypatch):
    monkeypatch.setenv("MPEPO_DB", str(tmp_path / "private.db"))
    subprocess.run([sys.executable, "-c", """
from app.private_search import app
from fastapi.testclient import TestClient
with TestClient(app) as c:
    assert c.get('/health').status_code == 200
    assert c.get('/v1/airports').status_code == 200
    assert c.post('/v1/flights/travelport/search', json={}).status_code == 422
    for path in ['/docs', '/v1/me', '/v1/flights/search', '/v1/flights/travelport/holds', '/v1/bookings']:
        assert c.post(path).status_code == c.get(path).status_code == 404
"""], check=True)
