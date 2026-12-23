"""Interactive local launch for the Travelport pre-production search."""
import os
import sys
from getpass import getpass

import uvicorn

from app.features.flights.travelport import KEYS


def main():
    for name in KEYS:
        key = "TRAVELPORT_" + name.upper()
        if not os.environ.get(key, "").strip():
            if not sys.stdin.isatty():
                raise SystemExit(f"Missing {key}. Use an interactive terminal.")
            value = getpass(f"{key} (masqué) : ")
            if not value.strip():
                raise SystemExit(f"Missing {key}")
            os.environ[key] = value
    uvicorn.run("app.main:app", host="127.0.0.1", port=8000, access_log=False)


if __name__ == "__main__":
    main()
