from datetime import datetime
from sqlmodel import SQLModel
from typing import Optional
from pydantic import field_validator

from app.core.permissions import validate_permission_map


class RoleCreate(SQLModel):
    name: str
    description: Optional[str] = None
    is_active: bool
    permissions: Optional[dict[str, str]] = None

    @field_validator("permissions")
    @classmethod
    def validate_permissions(cls, value):
        return validate_permission_map(value)

class RoleUpdate(SQLModel):
    """Role update payload.

    `permissions=None` preserves the stored map while `{}` clears it. There is
    no API action to reset a role to the built-in defaults.
    """

    name: Optional[str] = None
    description: Optional[str] = None
    is_active: Optional[bool] = None
    permissions: Optional[dict[str, str]] = None
    updated_at: Optional[datetime] = None

    @field_validator("permissions")
    @classmethod
    def validate_permissions(cls, value):
        return validate_permission_map(value)

class RoleRead(SQLModel):
    id: Optional[int] = None
    name: str
    description: Optional[str] = None
    is_active: Optional[bool] = None
    permissions: Optional[dict[str, str]] = None
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None

class RoleSimple(SQLModel):
    id: Optional[int] = None
    name: str
