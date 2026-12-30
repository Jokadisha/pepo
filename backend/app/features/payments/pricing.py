"""The only Mpepo retail rate. Never mutate provider quotes or charge payloads."""

from decimal import ROUND_HALF_UP, Decimal

from babel.numbers import get_currency_precision
from fastapi import HTTPException

RATE = Decimal("0.05")


def breakdown(amount, currency):
    net = Decimal(str(amount))
    unit = Decimal(1).scaleb(-get_currency_precision(currency))
    if not net.is_finite() or not 0 < net < 10**10 or net != net.quantize(unit):
        raise HTTPException(422, "Montant incompatible avec la devise")
    fee = (net * RATE).quantize(unit, rounding=ROUND_HALF_UP)
    return {
        "supplier_total": format(net, "f"),
        "fee_percent": 5,
        "mpepo_fee": format(fee, "f"),
        "total": format(net + fee, "f"),
    }


def retail(row):
    return {
        **row,
        **breakdown(row.get("supplier_total", row["total"]), row["currency"]),
    }
