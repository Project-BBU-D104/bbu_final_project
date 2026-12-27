from datetime import datetime
from sqlmodel import SQLModel
from typing import Annotated, Literal, Optional

from pydantic import PositiveInt, StringConstraints

from app.schemas.user.user import UserRead
from app.schemas.product.product import ProductRead
from app.schemas.warehouse.warehouse import WarehouseRead

AdjustmentReason = Annotated[str, StringConstraints(strip_whitespace=True, min_length=1)]
AdjustmentSource = Literal["count_correction", "damage", "expiry", "loss", "found", "other"]


class StockAdjustmentCreate(SQLModel):
    user_id: int
    product_id: int
    warehouse_id: int
    adjustment_type: str
    source_type: AdjustmentSource
    qty: PositiveInt
    reason: AdjustmentReason
    reference_no: str

class StockAdjustmentUpdate(SQLModel):
    product_id: Optional[int] = None
    warehouse_id: Optional[int] = None
    adjustment_type: Optional[str] = None
    source_type: Optional[AdjustmentSource] = None
    qty: Optional[PositiveInt] = None
    previous_qty: Optional[int] = None
    new_qty: Optional[int] = None
    reason: Optional[AdjustmentReason] = None
    reference_no: Optional[str] = None
    updated_at: Optional[datetime] = None

class StockAdjustmentRead(SQLModel):
    id: Optional[int] = None
    user: Optional[UserRead] = None
    product: Optional[ProductRead] = None
    warehouse: Optional[WarehouseRead] = None
    adjustment_type: str
    source_type: str
    qty: int
    previous_qty: int
    new_qty: int
    reason: str
    reference_no: str
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None