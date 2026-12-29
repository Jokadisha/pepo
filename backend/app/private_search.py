"""Private Travelport PP search behind a Unix socket and SSH only."""
import json
import os
from pathlib import Path

from fastapi import Request

from app.main import app

ALLOWED = {
    ("GET", "/health"),
    ("GET", "/v1/airports"),
    ("POST", "/v1/flights/travelport/search"),
    ("POST", "/v1/flights/travelport/price"),
}


@app.middleware("http")
async def restrict(request: Request, call_next):
    if (request.method, request.scope["path"]) not in ALLOWED:
        from fastapi.responses import JSONResponse
        return JSONResponse({"detail": "Route indisponible"}, status_code=404)
    return await call_next(request)


def run():
    import uvicorn

    values = json.loads(Path("/run/travelport.json").read_text())
    for name in ("CLIENT_ID", "CLIENT_SECRET", "USERNAME", "PASSWORD", "PCC"):
        os.environ["TRAVELPORT_" + name] = values[name]
    os.environ["MPEPO_STORE"] = "local"
    os.environ["MPEPO_DB"] = "/tmp/private.sqlite3"
    uvicorn.run(app, uds="/run/mpepo/api.sock", access_log=False, proxy_headers=False)


if __name__ == "__main__":
    run()
