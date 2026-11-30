from datetime import datetime, timezone
from sqlmodel import SQLModel
from typing import Optional
from pydantic import field_validator

from app.schemas.purchase.purchase import PurchaseRead
from app.schemas.supplier.supplier import SupplierSimple
from app.schemas.payment_type.payment_type import PaymentTypeSimple
from app.schemas.currency.currency import CurrencySimple

class PurchasePaymentCreate(SQLModel):
    payment_no: str
    purchase_id: int
    supplier_id: int
    payment_type_id: int
    currency_id: int
    amount: float
    payment_date: datetime
    status: str = "completed"
    note: Optional[str] = None

    @field_validator("payment_date")
    @classmethod
    def ensure_payment_date_timezone(cls, value: datetime) -> datetime:
        if value.tzinfo is None or value.utcoffset() is None:
            return value.replace(tzinfo=timezone.utc)
        return value

class PurchasePaymentUpdate(SQLModel):
    payment_no: Optional[str] = None
    purchase_id: Optional[int] = None
    supplier_id: Optional[int] = None
    payment_type_id: Optional[int] = None
    currency_id: Optional[int] = None
    amount: Optional[float] = None
    payment_date: Optional[datetime] = None
    status: Optional[str] = None
    note: Optional[str] = None
    updated_at: Optional[datetime] = None

    @field_validator("payment_date")
    @classmethod
    def ensure_payment_date_timezone(cls, value: Optional[datetime]) -> Optional[datetime]:
        if value is not None and (value.tzinfo is None or value.utcoffset() is None):
            return value.replace(tzinfo=timezone.utc)
        return value

class PurchasePaymentRead(SQLModel):
    id: Optional[int] = None
    payment_no: str
    purchase: PurchaseRead
    supplier: SupplierSimple
    payment_type: PaymentTypeSimple
    currency: CurrencySimple
    amount: float
    purchase_currency_amount: Optional[float] = None
    payment_date: datetime
    status: str
    note: Optional[str] = None
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None
