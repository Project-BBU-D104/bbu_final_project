from fastapi import HTTPException
from sqlmodel import Session, select
from app.models.currency import Currency
from app.models.purchase import Purchase
from app.schemas.currency.currency import CurrencyCreate, CurrencyUpdate
from datetime import datetime, timezone

def create_currency(session: Session, currency: CurrencyCreate):
    existing = session.exec(
        select(Currency).where(Currency.name == currency.name)
    ).first()

    if existing:
        raise HTTPException(
            status_code=400,
            detail="Currency name already exists."
        )
    
    db_currency = Currency.from_orm(currency)
    session.add(db_currency)
    session.commit()
    session.refresh(db_currency)

    return db_currency

def get_all_currency(session: Session):
    return session.exec(select(Currency)).all()

def get_currency(session: Session, currency_id: int):
    return session.get(Currency, currency_id)

def _locked_currency(session: Session, currency_id: int) -> Currency:
    currency = session.get(Currency, currency_id, with_for_update=True, populate_existing=True)
    if currency is None:
        raise HTTPException(
            status_code=404,
            detail="Currency not found."
        )
    return currency


def _protect_invoice_currency(session: Session, currency_id: int) -> None:
    invoice_id = session.exec(
        select(Purchase.id).where(Purchase.currency_id == currency_id).limit(1)
    ).first()
    if invoice_id is not None:
        session.rollback()
        raise HTTPException(409, "This currency is recorded on supplier invoices.")


def update_currency(session: Session, currency_id: int, currency: CurrencyUpdate):
    db_currency = _locked_currency(session, currency_id)
    if currency.code is not None and currency.code != db_currency.code:
        _protect_invoice_currency(session, currency_id)
    if db_currency:
        if currency.name is not None:
            db_currency.name = currency.name
        if currency.code is not None:
            db_currency.code = currency.code
        if currency.symbol is not None:
            db_currency.symbol = currency.symbol
        if currency.exchange_rate is not None:
            db_currency.exchange_rate = currency.exchange_rate
        if currency.is_default is not None:
            db_currency.is_default = currency.is_default
        if currency.status is not None:
            db_currency.status = currency.status

        db_currency.updated_at = datetime.now(timezone.utc)
        session.add(db_currency)
        session.commit()
        session.refresh(db_currency)
    return db_currency

def delete_currency(session: Session, currency_id: int):
    currency = _locked_currency(session, currency_id)
    _protect_invoice_currency(session, currency_id)
    session.delete(currency)
    session.commit()
    return {
        "message": "Currency deleted successfully",
        "currency": currency
    }
