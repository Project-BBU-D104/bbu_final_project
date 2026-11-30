from sqlmodel import SQLModel, Field,Relationship
from typing import Optional
from datetime import datetime, timezone
from app.models.supplier import Supplier
from app.models.purchase import Purchase
from app.models.payment_type import PaymentType
from app.models.currency import Currency
from decimal import Decimal

class PurchasePayment(SQLModel, table=True):
    __tablename__ = "purchase_payments"

    id: Optional[int] = Field(default=None, primary_key=True)
    supplier_id: int = Field(foreign_key="supplier.id")
    purchase_id: int = Field(foreign_key="purchases.id")
    payment_type_id: int = Field(foreign_key="payment_type.id")
    currency_id: int = Field(foreign_key="currency.id")
    payment_no: str
    amount: float
    purchase_currency_amount: Optional[Decimal] = Field(default=None, max_digits=18, decimal_places=2)
    payment_date: datetime
    note: str = ""
    status: str
    created_at: datetime = Field(default_factory=lambda: datetime.now(timezone.utc))
    updated_at: datetime = Field(default_factory=lambda: datetime.now(timezone.utc))

    supplier: Optional[Supplier] = Relationship(back_populates="purchase_payments")
    purchase: Optional[Purchase] = Relationship(back_populates="purchase_payments")
    payment_type: Optional[PaymentType] = Relationship(back_populates="purchase_payments")
    currency: Optional[Currency] = Relationship(back_populates="purchase_payments")
