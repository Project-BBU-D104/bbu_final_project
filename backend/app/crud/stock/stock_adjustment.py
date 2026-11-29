from sqlmodel import Session, select
from app.models.stock_adjustment import StockAdjustment
from app.models.product import Product
from app.models.user import User
from app.schemas.stock.stock_adjustment import StockAdjustmentCreate, StockAdjustmentUpdate
from datetime import datetime, timezone
from sqlalchemy.orm import selectinload
from fastapi import HTTPException
from app.models.warehouse_stock import WarehouseStock


def _stock_adjustment_options():
    """Load every relation required by StockAdjustmentRead."""
    return (
        selectinload(StockAdjustment.user).selectinload(User.role),
        selectinload(StockAdjustment.product).selectinload(Product.category),
        selectinload(StockAdjustment.product).selectinload(Product.unit),
        selectinload(StockAdjustment.product).selectinload(Product.currency),
        selectinload(StockAdjustment.warehouse),
    )


def generate_reference_no(session: Session) -> str:
    # Get the latest stock adjustment
    last_stock_adjustment = session.exec(
        select(StockAdjustment).order_by(StockAdjustment.id.desc())
    ).first()

    if last_stock_adjustment is None:
        return "SDJ001"

    # If previous invoice is SDJ001 -> number = 1
    try:
        last_number = int(last_stock_adjustment.reference_no.replace("SDJ", ""))
    except:
        last_number = last_stock_adjustment.id

    return f"SDJ{last_number + 1:04d}"

def _locked_adjustment_stock(session: Session, warehouse_id: int, product_id: int) -> WarehouseStock:
    stock = session.exec(
        select(WarehouseStock)
        .where(WarehouseStock.warehouse_id == warehouse_id, WarehouseStock.product_id == product_id)
        .order_by(WarehouseStock.id)
        .limit(1).with_for_update().execution_options(populate_existing=True)
    ).first()
    if stock is None:
        raise HTTPException(404, "Product not found in warehouse.")
    return stock


def _adjustment_delta(adjustment_type: str, qty: int) -> int:
    if qty <= 0:
        raise HTTPException(400, "Quantity must be a positive whole number.")
    if adjustment_type == "increase":
        return qty
    if adjustment_type == "decrease":
        return -qty
    raise HTTPException(400, "Invalid adjustment type.")


def create_stock_adjustment(session: Session, stock_adjustment: StockAdjustmentCreate):
    try:
        stock = _locked_adjustment_stock(session, stock_adjustment.warehouse_id, stock_adjustment.product_id)
        new_qty = stock.qty + _adjustment_delta(stock_adjustment.adjustment_type, stock_adjustment.qty)
        if new_qty < 0:
            raise HTTPException(400, "Insufficient stock.")

        data = stock_adjustment.model_dump()
        data["reference_no"] = data["reference_no"] or generate_reference_no(session)
        adjustment = StockAdjustment(**data, previous_qty=stock.qty, new_qty=new_qty)
        stock.qty = new_qty
        session.add(adjustment)
        session.commit()
    except Exception:
        session.rollback()
        raise
    session.refresh(adjustment)
    return adjustment

def get_all_stock_adjustments(session: Session):
    statement = select(StockAdjustment).options(*_stock_adjustment_options())
    return session.exec(statement).all()

def get_stock_adjustments(session: Session, stock_adjustment_id: int):
    statement = (
        select(StockAdjustment)
        .where(StockAdjustment.id == stock_adjustment_id)
        .options(*_stock_adjustment_options())
    )
    return session.exec(statement).first()

def update_stock_adjustment(
    session: Session, stock_adjustment_id: int, stock_adjustment: StockAdjustmentUpdate,
):
    try:
        adjustment = session.get(
            StockAdjustment, stock_adjustment_id, with_for_update=True, populate_existing=True,
        )
        if adjustment is None:
            return None

        data = stock_adjustment.model_dump(exclude_none=True)
        if (data.get("warehouse_id", adjustment.warehouse_id),
            data.get("product_id", adjustment.product_id)) != (
            adjustment.warehouse_id, adjustment.product_id,
        ):
            raise HTTPException(409, "An adjustment stays with its original product and warehouse. Use a stock transfer to move units.")

        reason = (data.get("reason", adjustment.reason) or "").strip()
        if not reason:
            raise HTTPException(400, "Enter a reason for this adjustment.")
        qty = data.get("qty", adjustment.qty)
        adjustment_type = data.get("adjustment_type", adjustment.adjustment_type)
        delta = _adjustment_delta(adjustment_type, qty)
        original_delta = _adjustment_delta(adjustment.adjustment_type, adjustment.qty)
        stock = _locked_adjustment_stock(session, adjustment.warehouse_id, adjustment.product_id)
        previous_qty = stock.qty - original_delta
        new_qty = previous_qty + delta
        if previous_qty < 0 or new_qty < 0:
            raise HTTPException(400, "Insufficient stock.")

        stock.qty = new_qty
        adjustment.sqlmodel_update({
            "user_id": data.get("user_id", adjustment.user_id),
            "adjustment_type": adjustment_type,
            "qty": qty,
            "previous_qty": previous_qty,
            "new_qty": new_qty,
            "reason": reason,
            "reference_no": data.get("reference_no", adjustment.reference_no),
            "updated_at": data.get("updated_at") or datetime.now(timezone.utc),
        })
        session.commit()
    except Exception:
        session.rollback()
        raise
    session.refresh(adjustment)
    return adjustment


def delete_stock_adjustment(session: Session, stock_adjustment_id: int):
    try:
        adjustment = session.get(
            StockAdjustment, stock_adjustment_id, with_for_update=True, populate_existing=True,
        )
        if adjustment is None:
            return None

        stock = _locked_adjustment_stock(session, adjustment.warehouse_id, adjustment.product_id)
        new_qty = stock.qty - _adjustment_delta(adjustment.adjustment_type, adjustment.qty)
        if new_qty < 0:
            raise HTTPException(400, "Stock cannot be negative.")

        stock.qty = new_qty
        session.delete(adjustment)
        session.commit()
    except Exception:
        session.rollback()
        raise
    return adjustment
