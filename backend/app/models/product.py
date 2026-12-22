from sqlmodel import SQLModel, Field, Relationship
from typing import Optional, List, TYPE_CHECKING
from datetime import datetime, timezone
from app.models.category import Category

from decimal import Decimal
from sqlalchemy import Numeric

if TYPE_CHECKING:
    from app.models.purchase_item import PurchaseItem
    from app.models.purchase_item import PurchaseItem
    from app.models.stock_adjustment import StockAdjustment
    from app.models.warehouse_stock import WarehouseStock
    from app.models.product_transfer_item  import ProductTransferItem
    from app.models.sale_items import SaleItems
    from app.models.purchase_request_items import PurchaseRequestItems
    from app.models.currency import Currency
    from app.models.unit import Unit


class Product(SQLModel, table=True):
    __tablename__ = "product"

    id: Optional[int] = Field(default=None, primary_key=True)
    category_id: int = Field(foreign_key="categories.id")
    currency_id: int = Field(foreign_key="currency.id")
    unit_id: int = Field(foreign_key="unit.id")
    name: str
    barcode: str
    photo: str
    cost_price: Decimal = Field(
        default=Decimal("0.00"),
        sa_type=Numeric(12, 2)
    )

    sale_price: Decimal = Field(
        default=Decimal("0.00"),
        sa_type=Numeric(12, 2)
    )
    description: Optional[str] = None
    deleted_at: datetime = Field(default_factory=lambda: datetime.now(timezone.utc))
    created_at: datetime = Field(default_factory=lambda: datetime.now(timezone.utc))
    updated_at: datetime = Field(default_factory=lambda: datetime.now(timezone.utc))

    category: Optional["Category"] = Relationship(back_populates="products")
    currency: Optional["Currency"] = Relationship(back_populates="products")
    unit: Optional["Unit"] = Relationship(back_populates="products")
    product_transfer_items: List["ProductTransferItem"] = Relationship(back_populates="product")
    stock_adjustments: List["StockAdjustment"] = Relationship(back_populates="product")
    warehouse_stock: List["WarehouseStock"] = Relationship(back_populates="product")
    purchase_items: List["PurchaseItem"] = Relationship(back_populates="product")
    sale_items: List["SaleItems"] = Relationship(back_populates="product")
    purchase_request_items: List["PurchaseRequestItems"] = Relationship(
        back_populates="product"
    )

    @property
    def warehouse(self):
        """Warehouse this product belongs to, taken from its warehouse stock rows."""
        if self.warehouse_stock:
            return self.warehouse_stock[0].warehouse
        return None

    @property
    def stock_qty(self) -> int:
        """Total quantity on hand across all warehouses."""
        return sum(stock.qty for stock in self.warehouse_stock or [])

    @property
    def stock_by_warehouse(self) -> list[dict]:
        """Quantity on hand in each warehouse, including zero-qty rows."""
        rows = [
            {
                "warehouse_id": stock.warehouse_id,
                "warehouse_name": stock.warehouse.name if stock.warehouse else "",
                "qty": stock.qty,
            }
            for stock in self.warehouse_stock or []
        ]
        return sorted(rows, key=lambda row: (row["warehouse_name"], row["warehouse_id"]))
