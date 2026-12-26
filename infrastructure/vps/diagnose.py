"""Run on stdin in the existing container. No raw headers, errors or bodies."""
import json
import os
import ssl
from datetime import date, timedelta
from pathlib import Path

import httpx
from fastapi import HTTPException
from app.features.flights.travelport import AUTH, Search, Travelport


def observe(response):
    stage = "OAuth" if response.request.url == AUTH else "Air Search"
    print(stage, "HTTP", response.status_code, flush=True)
    response.read()
    try:
        body = response.json()
    except ValueError:
        print(stage, "non JSON")
        return
    if not isinstance(body, dict):
        return
    if stage == "OAuth":
        for reason in ("invalid_grant", "invalid_client", "unauthorized_client"):
            if body.get("error") == reason:
                print("OAuth", reason)
        return
    root = body.get("CatalogProductOfferingsResponse") or {}
    errors = (root.get("Result") or {}).get("Error") or []
    for error in errors[:3]:
        code = str(error.get("Code", ""))
        print("Erreur metier", code if code.isdecimal() and len(code) <= 7 else "sans code numerique")
    catalog = root.get("CatalogProductOfferings") or {}
    print("Offres brutes", len(catalog.get("CatalogProductOffering") or []))


def main():
    values = json.loads(Path("/run/travelport.json").read_text())
    for name in ("CLIENT_ID", "CLIENT_SECRET", "USERNAME", "PASSWORD", "PCC"):
        os.environ["TRAVELPORT_" + name] = values[name]
    with httpx.Client(verify=ssl.create_default_context(), trust_env=False, timeout=35,
                      event_hooks={"response": [observe]}) as client:
        provider = Travelport(client)
        provider.bearer()
        for dest in ("FBM", "NBO"):
            print("FIH", dest, flush=True)
            query = Search(origin="FIH", destination=dest, departure=date.today()+timedelta(days=30),
                           adults=1, cabin="Economy")
            try:
                rows = provider.search(query)
                print("Offres lues", len(rows))
            except HTTPException as exc:
                print("API", exc.status_code, exc.detail)
                if exc.__context__:
                    print("Cause", type(exc.__context__).__name__)
                if exc.status_code != 502 or isinstance(exc.__context__, httpx.HTTPError):
                    break


if __name__ == "__main__":
    try:
        main()
    except Exception as exc:
        print("Diagnostic interrompu", type(exc).__name__)
        if exc.__cause__:
            print("Cause", type(exc.__cause__).__name__)
        raise SystemExit(1) from None
