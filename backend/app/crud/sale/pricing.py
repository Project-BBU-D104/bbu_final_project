from decimal import Decimal, ROUND_HALF_UP

from fastapi import HTTPException
from sqlmodel import Session, select

from app.models.currency import Currency
from app.models.system_configuration import SystemConfiguration


def pos_currency(session: Session, configuration_id: int | None):
    if configuration_id is not None:
        config = session.get(SystemConfiguration, configuration_id)
        if config is not None:
            return session.get(Currency, config.default_currency_id)
    return session.exec(select(Currency).order_by(
        Currency.is_default.desc(), (Currency.code == "KHR").desc(), Currency.id
    )).first()


def pos_unit_price(price, source: Currency, target: Currency) -> Decimal:
    source_rate = Decimal(str(source.exchange_rate))
    target_rate = Decimal(str(target.exchange_rate))
    if not all(rate.is_finite() and rate > 0 for rate in (source_rate, target_rate)):
        raise HTTPException(400, "A currency exchange rate is invalid.")
    precision = Decimal("1") if target.code.upper() == "KHR" else Decimal("0.01")
    return (Decimal(str(price)) * target_rate / source_rate).quantize(
        precision, rounding=ROUND_HALF_UP
    )
