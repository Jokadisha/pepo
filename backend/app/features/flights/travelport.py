"""Read-only TripServices Air v11. No production host or demo fallback."""

import json
import os
import re
from decimal import Decimal, InvalidOperation
from threading import Lock
from time import monotonic

import httpx
from fastapi import APIRouter, Depends, HTTPException, Request

from app.core.store import identity
from app.features.flights.routes import Search

router = APIRouter(tags=["Travelport préproduction"])
AUTH = "https://auth.pp.travelport.net/oauth/token"
SEARCH = "https://api.pp.travelport.net/11/air/catalog/search/catalogproductofferings"
KEYS = ("client_id", "client_secret", "username", "password", "access_group")


def payload(q: Search):
    legs = [(q.origin, q.destination, q.departure)]
    if q.inbound:
        legs.append((q.destination, q.origin, q.inbound))
    body = {
        "@type": "CatalogProductOfferingsRequestAir",
        "offersPerPage": 25,
        "contentSourceList": ["GDS"],
        "PassengerCriteria": [
            {
                "@type": "PassengerCriteria",
                "number": q.adults,
                "passengerTypeCode": "ADT",
            }
        ],
        "SearchCriteriaFlight": [
            {
                "@type": "SearchCriteriaFlight",
                "legSequence": i,
                "departureDate": day.isoformat(),
                "From": {"value": src},
                "To": {"value": dst},
            }
            for i, (src, dst, day) in enumerate(legs, 1)
        ],
        "SearchModifiersAir": {
            "@type": "SearchModifiersAir",
            "CabinPreference": [{"preferenceType": "Permitted", "cabins": [q.cabin]}],
        },
    }
    return {
        "CatalogProductOfferingsQueryRequest": {"CatalogProductOfferingsRequest": body}
    }


def offers(data, q):
    root = data["CatalogProductOfferingsResponse"]
    if root.get("Result", {}).get("Error"):
        raise ValueError("Provider error")
    rows = root["CatalogProductOfferings"]["CatalogProductOffering"]
    if not isinstance(rows, list):
        raise ValueError
    if not rows:
        return []
    refs = root["ReferenceList"]
    flights = {f["id"]: f for block in refs for f in block.get("Flight", [])}
    products = {p["id"]: p for block in refs for p in block.get("Product", [])}
    legs = {1: [], 2: []}
    for row in rows:
        seq = int(row["sequence"])
        if seq not in legs:
            raise ValueError
        for option in row["ProductBrandOptions"]:
            for item in option["ProductBrandOffering"]:
                price = item["BestCombinablePrice"]
                amount = Decimal(str(price["TotalPrice"]))
                currency = price["CurrencyCode"]["value"]
                if (
                    not amount.is_finite()
                    or not 0 < amount < 10**10
                    or amount.as_tuple().exponent < -6
                    or not re.fullmatch("[A-Z]{3}", currency)
                ):
                    raise ValueError
                ids = option.get("flightRefs")
                if not ids:
                    product = products[item["Product"][0]["productRef"]]
                    ids = [
                        seg["Flight"]["FlightRef"] for seg in product["FlightSegment"]
                    ]
                segments = []
                for key in ids:
                    f = flights[key]
                    dep, arr = f["Departure"], f["Arrival"]
                    segments.append(
                        dict(
                            flight=f"{f['carrier']}{f['number']}",
                            origin=dep["location"],
                            destination=arr["location"],
                            depart=dep["date"] + "T" + dep["time"],
                            arrive=arr["date"] + "T" + arr["time"],
                        )
                    )
                src, dst, day = (
                    (q.origin, q.destination, q.departure)
                    if seq == 1
                    else (q.destination, q.origin, q.inbound)
                )
                if (
                    not day
                    or segments[0]["origin"] != src
                    or segments[-1]["destination"] != dst
                    or not segments[0]["depart"].startswith(day.isoformat() + "T")
                ):
                    raise ValueError
                codes = item.get("CombinabilityCode", [])
                if not isinstance(codes, list):
                    raise ValueError
                legs[seq].append((currency, amount, set(codes) - {"j0", ""}, segments))
    # BestCombinablePrice covers the entire journey, never add the two leg prices.
    result = []
    seen = set()
    for currency, amount, codes, out in legs[1]:
        for back in legs[2] if q.inbound else [None]:
            if back and (
                back[:2] != (currency, amount) or not codes.intersection(back[2])
            ):
                continue
            inbound = back[3] if back else []
            key = (
                currency,
                amount,
                tuple((s["flight"], s["depart"]) for s in out + inbound),
            )
            if key in seen:
                continue
            seen.add(key)
            result.append(
                dict(
                    source="travelport_pp",
                    bookable=False,
                    currency=currency,
                    total=format(amount, "f"),
                    outbound=out,
                    inbound=inbound,
                )
            )
            if len(result) >= 50:
                return result
    if not result:
        raise ValueError
    return result


class Travelport:
    def __init__(self, client):
        self.client = client
        self.lock = Lock()
        self.token = None
        self.expiry = 0
        self.settings = {k: os.getenv("TRAVELPORT_" + k.upper(), "") for k in KEYS}
        self.calls = []

    def bearer(self, rejected=None):
        with self.lock:
            if self.token and self.token != rejected and monotonic() < self.expiry:
                return self.token
            self.token = None
            started = monotonic()
            response = self.client.post(
                AUTH,
                data={
                    "grant_type": "password",
                    **{k: self.settings[k] for k in KEYS[:-1]},
                },
            )
            response.raise_for_status()
            body = response.json()
            token = body["access_token"]
            ttl = int(body["expires_in"])
            if not isinstance(token, str) or not token.strip() or ttl <= 0:
                raise ValueError
            self.expiry = started + ttl - min(60, ttl / 5)
            self.token = token
            return token

    def search(self, q):
        if not all(v.strip() for v in self.settings.values()):
            raise HTTPException(503, "Travelport non configuré")
        with self.lock:
            now = monotonic()
            self.calls = [t for t in self.calls if now - t < 60]
            if len(self.calls) >= 30:
                raise HTTPException(
                    429, "Quota local atteint", headers={"Retry-After": "60"}
                )
            self.calls.append(now)
        try:
            token = None
            for attempt in range(2):
                token = self.bearer(token)
                response = self.client.post(
                    SEARCH,
                    json=payload(q),
                    headers={
                        "Authorization": "Bearer " + token,
                        "XAUTH_TRAVELPORT_ACCESSGROUP": self.settings["access_group"],
                        "Accept": "application/json",
                        "Accept-Encoding": "gzip",
                        "Accept-Version": "11",
                        "Content-Version": "11",
                    },
                )
                if response.status_code == 401 and attempt == 0:
                    continue
                response.raise_for_status()
                return offers(json.loads(response.content, parse_float=Decimal), q)
        except httpx.TimeoutException:
            raise HTTPException(504, "Délai Travelport dépassé") from None
        except httpx.HTTPStatusError as exc:
            if exc.response.status_code == 429:
                raise HTTPException(503, "Quota Travelport atteint") from None
            raise HTTPException(502, "Requête Travelport refusée") from None
        except (
            httpx.HTTPError,
            ValueError,
            KeyError,
            TypeError,
            IndexError,
            AttributeError,
            InvalidOperation,
            OverflowError,
        ):
            raise HTTPException(
                502, "Réponse Travelport indisponible ou invalide"
            ) from None


@router.post("/flights/travelport/search")
def search(q: Search, request: Request, uid: str = Depends(identity)):
    return request.app.state.travelport.search(q)
