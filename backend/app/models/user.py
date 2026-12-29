from datetime import datetime, timezone

from sqlmodel import SQLModel, Field, Relationship
from sqlalchemy import JSON, Column
from typing import Optional, List, Dict, TYPE_CHECKING

if TYPE_CHECKING:
    from app.models.audit_logs import AuditLogs
    from app.models.stock_adjustment import StockAdjustment
    from app.models.purchase import Purchase
    from app.models.sale import Sale
    from app.models.sale_payment import SalePayment
    from app.models.role import Role
    from app.models.system_configuration import SystemConfiguration

class User(SQLModel, table=True):
    id: Optional[int] = Field(default=None, primary_key=True)
    name: str = Field(index=True)
    email: str
    password: str
    role_id: int = Field(foreign_key="role.id")
    system_configuration_id: Optional[int] = Field(
        default=None, foreign_key="system_configuration.id"
    )
    phone: Optional[str]
    photo: Optional[str]
    created_at: datetime = Field(default_factory=lambda: datetime.now(timezone.utc))
    updated_at: datetime = Field(default_factory=lambda: datetime.now(timezone.utc))
    is_active: bool = Field(default=False)
    permissions: Optional[Dict[str, str]] = Field(
        default=None, sa_column=Column(JSON, nullable=True)
    )
    failed_login_attempts: int = Field(default=0)
    lockout_count: int = Field(default=0)
    locked_until: Optional[datetime] = Field(default=None)

    audit_logs: List["AuditLogs"] = Relationship(back_populates="user")
    stock_adjustments: List["StockAdjustment"] = Relationship(back_populates="user")
    purchases: List["Purchase"] = Relationship(back_populates="user")
    sales: List["Sale"] = Relationship(back_populates="user")
    sale_payments: List["SalePayment"] = Relationship(back_populates="user")
    role: Optional["Role"] = Relationship(back_populates="users")
    system_configuration: Optional["SystemConfiguration"] = Relationship(
        back_populates="users"
    )