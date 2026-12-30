"""Travelport Air v11 pre-production only."""

import json
import os
import re
from collections import OrderedDict
from decimal import Decimal, InvalidOperation
from threading import Lock
from time import monotonic
from uuid import UUID, uuid4

import httpx
from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, ConfigDict

from app.core.store import identity
from app.features.payments.pricing import retail
from app.features.flights.routes import Search as BaseSearch
from pydantic import Field as AirportField


class Search(BaseSearch):
    origin: str = AirportField(pattern="^[A-Z]{3}$")
    destination: str = AirportField(pattern="^[A-Z]{3}$")


router = APIRouter(tags=["Travelport préproduction"])
AUTH = "https://auth.pp.travelport.net/oauth/token"
SEARCH = "https://api.pp.travelport.net/11/air/catalog/search/catalogproductofferings"
AIR = "https://api.pp.travelport.net/11/air/"
PRICE = AIR + "price/offers/buildfromcatalogproductofferings"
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


def price_payload(ref):
    catalog, selections = ref

    def identifier(value):
        return {"Identifier": {"value": value}}

    return {
        "OfferQueryBuildFromCatalogProductOfferings": {
            "BuildFromCatalogProductOfferingsRequest": {
                "@type": "BuildFromCatalogProductOfferingsRequestAir",
                "CatalogProductOfferingsIdentifier": identifier(catalog),
                "CatalogProductOfferingSelection": [
                    {
                        "CatalogProductOfferingIdentifier": identifier(oid),
                        "ProductIdentifier": [identifier(pid)],
                    }
                    for oid, pid in selections
                ],
            }
        }
    }


def offers(data, q, references=None):
    root = data["CatalogProductOfferingsResponse"]
    if root.get("Result", {}).get("Error"):
        raise ValueError("Provider error")
    rows = root["CatalogProductOfferings"]["CatalogProductOffering"]
    if not isinstance(rows, list):
        raise TypeError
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
                amount, currency = read_price(price)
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
                        {
                            "flight": f"{f['carrier']}{f['number']}",
                            "origin": dep["location"],
                            "destination": arr["location"],
                            "depart": dep["date"] + "T" + dep["time"],
                            "arrive": arr["date"] + "T" + arr["time"],
                        }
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
                    raise TypeError
                legs[seq].append(
                    (
                        currency,
                        amount,
                        set(codes) - {"j0", ""},
                        segments,
                        (
                            row.get("id"),
                            (item.get("Product") or [{}])[0].get("productRef"),
                        ),
                    )
                )
    # BestCombinablePrice covers the entire journey, never add the two leg prices.
    result = []
    seen = set()
    for currency, amount, codes, out, selection in legs[1]:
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
            if references is not None:
                catalog = (
                    root["CatalogProductOfferings"].get("Identifier", {}).get("value")
                )
                selections = [selection] + ([back[4]] if back else [])
                references.append(
                    (catalog, selections)
                    if catalog and all(a and b for a, b in selections)
                    else None
                )
            result.append(
                {
                    "source": "travelport_pp",
                    "bookable": False,
                    "currency": currency,
                    "total": format(amount, "f"),
                    "outbound": out,
                    "inbound": inbound,
                }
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
        self.pcc = os.getenv("TRAVELPORT_PCC", "").strip().upper().replace("-", "_")
        self.cache = OrderedDict()

    def remember(self, uid, kind, value, seconds=300):
        key = str(uuid4())
        with self.lock:
            while len(self.cache) >= 3000:
                self.cache.popitem(last=False)
            self.cache[key] = (uid, kind, monotonic() + seconds, value)
        return key

    def lookup(self, uid, kind, key, consume=False):
        with self.lock:
            row = self.cache.get(str(key))
            if not row or row[0] != uid or row[1] != kind or row[2] <= monotonic():
                raise HTTPException(404, "Référence expirée ou inconnue")
            if consume:
                del self.cache[str(key)]
            return row[3]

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

    def request(self, url, body, method="POST"):
        if not url.startswith(AIR):
            raise ValueError("Invalid endpoint")
        group = self.settings["access_group"].strip()
        if not all(self.settings[k].strip() for k in KEYS[:-1]) or not (
            group or re.fullmatch(r"[A-Z0-9]{4}_1[GVP]", self.pcc)
        ):
            raise HTTPException(503, "Travelport non configuré")
        with self.lock:
            now = monotonic()
            self.calls = [t for t in self.calls if now - t < 60]
            if len(self.calls) >= 30 and method != "DELETE":
                raise HTTPException(
                    429, "Quota local atteint", headers={"Retry-After": "60"}
                )
            self.calls.append(now)
        routing = (
            {"XAUTH_TRAVELPORT_ACCESSGROUP": group}
            if group
            else {"TVP-PCC-CORE": self.pcc}
        )
        try:
            token = None
            for attempt in range(2):
                token = self.bearer(token)
                response = self.client.request(
                    method,
                    url,
                    json=body,
                    headers={
                        **routing,
                        "Authorization": "Bearer " + token,
                        "Accept": "application/json",
                        "Accept-Encoding": "gzip",
                        "Accept-Version": "11",
                        "Content-Version": "11",
                    },
                )
                if (
                    response.status_code == 401
                    and not attempt
                    and (url in (SEARCH, PRICE) or method in ("GET", "DELETE"))
                ):
                    continue
                response.raise_for_status()
                if method == "DELETE" and response.status_code != 204:
                    raise invalid()
                if response.status_code == 204:
                    return {}
                data = json.loads(response.content, parse_float=Decimal)
                if not isinstance(data, dict) or any(
                    isinstance(v, dict) and (v.get("Result") or {}).get("Error")
                    for v in data.values()
                ):
                    raise HTTPException(502, "Erreur métier Travelport")
                return data
        except httpx.TimeoutException:
            raise HTTPException(504, "Délai Travelport dépassé") from None
        except httpx.HTTPStatusError as exc:
            if exc.response.status_code == 429:
                raise HTTPException(503, "Quota Travelport atteint") from None
            raise HTTPException(502, "Requête Travelport refusée") from None
        except (httpx.HTTPError, ValueError, TypeError, AttributeError):
            raise HTTPException(502, "Transport Travelport indisponible") from None

    def search(self, q, uid="local-demo"):
        refs = []
        try:
            rows = offers(self.request(SEARCH, payload(q)), q, refs)
            for row, ref in zip(rows, refs, strict=True):
                if ref:
                    row["offer_id"] = self.remember(
                        uid, "offer", (ref, row.copy(), q.adults)
                    )
            return rows
        except PARSE_ERRORS:
            raise invalid() from None

    def price(self, uid, key):
        ref, original, count = self.lookup(uid, "offer", key)
        try:
            result = self.request(PRICE, price_payload(ref))["OfferListResponse"]
            items = result["OfferID"]
            if len(items) != 1:
                raise ValueError
            total, currency = read_price(items[0]["Price"])
            changed = currency != original["currency"] or total != Decimal(
                original["total"]
            )
            quote_id = self.remember(uid, "quote", (ref, count, total, currency, original), 180)
            return {
                "quote_id": quote_id,
                "total": format(total, "f"),
                "currency": currency,
                "changed": changed,
                "source": "travelport_pp",
                "expires_in": 180,
                "bookable": False,
            }
        except PARSE_ERRORS:
            raise invalid() from None


PARSE_ERRORS = (
    ValueError,
    KeyError,
    TypeError,
    IndexError,
    AttributeError,
    InvalidOperation,
    OverflowError,
)


def invalid():
    return HTTPException(502, "Réponse Travelport invalide")


def read_price(price):
    value = Decimal(str(price["TotalPrice"]))
    currency = price["CurrencyCode"]["value"]
    if (
        not value.is_finite()
        or not 0 < value < 10**10
        or value.as_tuple().exponent < -6
        or not re.fullmatch("[A-Z]{3}", currency)
    ):
        raise ValueError
    return value, currency


class PriceRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    offer_id: UUID


@router.post("/flights/travelport/search")
def search(q: Search, request: Request, uid: str = Depends(identity)):
    return [retail(item) for item in request.app.state.travelport.search(q, uid)]


@router.post("/flights/travelport/price")
def price(data: PriceRequest, request: Request, uid: str = Depends(identity)):
    return retail(request.app.state.travelport.price(uid, data.offer_id))
