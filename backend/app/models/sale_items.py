from sqlmodel import SQLModel, Field,Relationship
from typing import Optional,TYPE_CHECKING
from datetime import datetime, timezone
from decimal import Decimal
from sqlalchemy import Numeric
from app.models.product import Product

if TYPE_CHECKING:
    from app.models.sale import Sale

class SaleItems(SQLModel, table=True):
    __tablename__ = "sale_items"

    id: Optional[int] = Field(default=None, primary_key=True)
    sale_id: int = Field(foreign_key="sales.id")
    product_id: int = Field(foreign_key="product.id")
    warehouse_id: int | None = Field(default=None, foreign_key="warehouses.id")
    qty: int
    sale_price: Decimal = Field(sa_type=Numeric(12, 2))
    subtotal: Decimal = Field(sa_type=Numeric(12, 2))
    original_unit_price: Optional[Decimal] = Field(default=None, sa_type=Numeric(12, 2))
    original_currency_code: Optional[str] = None
    original_currency_symbol: Optional[str] = None
    created_at: datetime = Field(default_factory=lambda: datetime.now(timezone.utc))
    updated_at: datetime = Field(default_factory=lambda: datetime.now(timezone.utc))

    sales: Optional["Sale"] = Relationship(back_populates="sale_items")
    product: Optional[Product] = Relationship(back_populates="sale_items")
