import pytest
from fastapi import HTTPException

from app.features.administration.operations import loyalty, totals
from app.features.payments.pricing import retail


@pytest.mark.parametrize(
    "amount, currency, fee, final",
    [
        ("250", "USD", "12.50", "262.50"),
        ("12.30", "GBP", "0.62", "12.92"),
        ("0.10", "EUR", "0.01", "0.11"),
        ("10000", "CDF", "500.00", "10500.00"),
        ("1010", "XOF", "51", "1061"),
        ("1.010", "KWD", "0.051", "1.061"),
    ],
)
def test_retention(amount, currency, fee, final):
    source = {"total": amount, "currency": currency}
    priced = retail(source)
    assert priced["total"] == final and priced["mpepo_fee"] == fee
    assert source["total"] == amount and retail(priced) == priced


def test_invalid_fraction():
    with pytest.raises(HTTPException):
        retail({"total": "20.95", "currency": "XOF"})


def test_recognition():
    booking = retail({"total": "250", "currency": "USD", "status": "held"})
    issued = dict(booking, status="ticketed_pp", tickets=["one", "two"])
    assert totals([booking]) == {}
    assert totals([booking, issued, dict(issued, currency="EUR")]) == {
        "USD": "12.50",
        "EUR": "12.50",
    }
    assert loyalty([booking, issued, issued]) == 2
