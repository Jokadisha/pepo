"""Interactive local launch for the Travelport pre-production search."""

import os
import sys
from getpass import getpass

import uvicorn

from app.features.flights.travelport import KEYS


def main():
    for name in (
        *KEYS[:-1],
        "access_group" if os.getenv("TRAVELPORT_ACCESS_GROUP", "").strip() else "pcc",
    ):
        key = "TRAVELPORT_" + name.upper()
        if not os.environ.get(key, "").strip():
            if not sys.stdin.isatty():
                raise SystemExit(f"Missing {key}. Use an interactive terminal.")
            value = getpass(f"{key} (masqué) : ")
            if not value.strip():
                raise SystemExit(f"Missing {key}")
            os.environ[key] = value
    if sys.argv[1:] == ["--smoke"]:
        import ssl
        from datetime import date, timedelta

        import httpx
        from fastapi import HTTPException

        from app.features.flights.travelport import Search, Travelport
        from app.features.flights.workbench import check

        with httpx.Client(
            verify=ssl.create_default_context(), trust_env=False, timeout=35
        ) as client:
            provider = Travelport(client)
            for city, back in [("NBO", False), ("NBO", True), ("FBM", False)]:
                day = date.today() + timedelta(days=30)
                query = Search(
                    origin="FIH",
                    destination=city,
                    departure=day,
                    inbound=day + timedelta(days=7) if back else None,
                    adults=1,
                    cabin="Economy",
                )
                try:
                    offers = provider.search(query)
                    key = next(
                        (r.get("offer_id") for r in offers if r.get("offer_id")), None
                    )
                    if not key:
                        raise SystemExit("Aucune offre avec références")
                    price = provider.price("local-demo", key)
                    result = check(provider, "local-demo", price["quote_id"])
                    print(city, day, query.inbound, len(offers), result)
                except HTTPException as error:
                    raise SystemExit(error.detail) from None
        return
    uvicorn.run("app.main:app", host="127.0.0.1", port=8000, access_log=False)


if __name__ == "__main__":
    main()
