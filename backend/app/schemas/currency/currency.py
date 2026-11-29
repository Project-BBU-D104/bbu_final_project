from datetime import datetime
from sqlmodel import SQLModel
from typing import Annotated, Optional
from pydantic import Field, field_validator

ExchangeRate = Annotated[float, Field(gt=0, allow_inf_nan=False)]

class CurrencyCreate(SQLModel):
    name: str
    code: str
    symbol: str
    exchange_rate: ExchangeRate
    is_default: bool
    status: bool

    @field_validator("name")
    @classmethod
    def validate_name(cls, v):
        if not v.strip():
            raise ValueError("Name cannot be empty")
        return v

class CurrencyUpdate(SQLModel):
    name: Optional[str] = None
    code: Optional[str] = None
    symbol: Optional[str] = None
    exchange_rate: Optional[ExchangeRate] = None
    is_default: Optional[bool] = None
    status: Optional[bool] = None
    updated_at: Optional[datetime] = None

    @field_validator("exchange_rate")
    @classmethod
    def require_exchange_rate_if_supplied(cls, value: float | None) -> float:
        if value is None:
            raise ValueError("Exchange rate must be greater than zero.")
        return value

class CurrencyRead(SQLModel):
    id: Optional[int] = None
    name: str
    code: str
    symbol: str
    exchange_rate: float
    is_default: bool
    status: bool
    created_at: Optional[datetime] = None
    updated_at: Optional[datetime] = None

class CurrencySimple(SQLModel):
    id: Optional[int] = None
    name: str
    code: str
    symbol: str
