from sqlmodel import SQLModel, Field, Relationship
from sqlalchemy import JSON, Column
from typing import TYPE_CHECKING, Optional, List, Dict
from datetime import datetime, timezone

if TYPE_CHECKING:
    from app.models.user import User

class Role(SQLModel, table=True):
    __tablename__ = "role"

    id: Optional[int] = Field(default=None, primary_key=True)
    name: str
    description: Optional[str] = None
    is_active: Optional[bool] = None
    permissions: Optional[Dict[str, str]] = Field(
        default=None, sa_column=Column(JSON, nullable=True)
    )
    created_at: datetime = Field(default_factory=lambda: datetime.now(timezone.utc))
    updated_at: datetime = Field(default_factory=lambda: datetime.now(timezone.utc))

    users: List["User"] = Relationship(back_populates="role")