import pytest
from pydantic import ValidationError

from app.crud.currency.currency import update_currency
from app.schemas.currency.currency import CurrencyCreate, CurrencyUpdate


@pytest.mark.parametrize("rate", ["", "0", "-1", "NaN", "Infinity", "-Infinity", "1e309", None])
@pytest.mark.parametrize("schema", [
    lambda rate: CurrencyCreate(
        name="Test", code="TST", symbol="T", is_default=False, status=True, exchange_rate=rate,
    ),
    lambda rate: CurrencyUpdate(exchange_rate=rate),
])
def test_exchange_rate_requires_finite_positive_value(schema, rate):
    with pytest.raises(ValidationError):
        schema(rate)


def test_exchange_rate_accepts_fraction_and_omission(session, seed):
    assert CurrencyCreate(
        name="Test", code="TST", symbol="T", exchange_rate="0.25", is_default=False, status=True,
    ).exchange_rate == 0.25
    currency_id = seed["currency"].id
    assert update_currency(session, currency_id, CurrencyUpdate(exchange_rate=0.25)).exchange_rate == 0.25
    assert update_currency(session, currency_id, CurrencyUpdate(status=False)).exchange_rate == 0.25
