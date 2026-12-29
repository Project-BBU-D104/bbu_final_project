from sqlmodel import Session, select
from app.models.stock_adjustment import StockAdjustment
from app.models.product import Product
from app.models.user import User
from app.schemas.stock.stock_adjustment import StockAdjustmentCreate, StockAdjustmentUpdate
from datetime import datetime, timezone
from sqlalchemy.orm import selectinload
from fastapi import HTTPException
from app.crud.warehouse.warehouse_stock import get_stock_by_product_and_warehouse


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

def _adjustment_delta(adjustment_type: str, qty: int) -> int:
    if qty <= 0:
        raise HTTPException(400, "Quantity must be a positive whole number.")
    if adjustment_type == "increase":
        return qty
    if adjustment_type == "decrease":
        return -qty
    raise HTTPException(400, "Invalid adjustment type.")


def _validate_source(adjustment_type: str, source_type: str, reference_no: str) -> None:
    if adjustment_type == "increase" and source_type not in ("count_correction", "found"):
        raise HTTPException(400, "Increase adjustments only allow count correction or found stock.")
    if adjustment_type == "increase" and source_type == "found" and not reference_no.strip():
        raise HTTPException(400, "Enter a reference number for found stock.")


def create_stock_adjustment(session: Session, stock_adjustment: StockAdjustmentCreate):
    try:
        reference_no = (stock_adjustment.reference_no or "").strip()
        _validate_source(stock_adjustment.adjustment_type, stock_adjustment.source_type, reference_no)
        stock = get_stock_by_product_and_warehouse(
            session, stock_adjustment.warehouse_id, stock_adjustment.product_id, lock=True,
        )
        new_qty = stock.qty + _adjustment_delta(stock_adjustment.adjustment_type, stock_adjustment.qty)
        if new_qty < 0:
            raise HTTPException(400, "Insufficient stock.")

        data = stock_adjustment.model_dump()
        data["reference_no"] = reference_no or generate_reference_no(session)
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
        source_type = data.get("source_type", adjustment.source_type)
        reference_no = (data.get("reference_no", adjustment.reference_no) or "").strip()
        if any(key in data for key in ("adjustment_type", "source_type", "qty", "reference_no")):
            _validate_source(adjustment_type, source_type, reference_no)
        delta = _adjustment_delta(adjustment_type, qty)
        original_delta = _adjustment_delta(adjustment.adjustment_type, adjustment.qty)
        stock = get_stock_by_product_and_warehouse(
            session, adjustment.warehouse_id, adjustment.product_id, lock=True,
        )
        if delta != original_delta:
            previous_qty = stock.qty - original_delta
            new_qty = previous_qty + delta
            if previous_qty < 0 or new_qty < 0:
                raise HTTPException(400, "Insufficient stock.")
            stock.qty = new_qty
            adjustment.previous_qty = previous_qty
            adjustment.new_qty = new_qty

        adjustment.sqlmodel_update({
            "adjustment_type": adjustment_type,
            "source_type": source_type,
            "qty": qty,
            "reason": reason,
            "reference_no": reference_no,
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

        stock = get_stock_by_product_and_warehouse(
            session, adjustment.warehouse_id, adjustment.product_id, lock=True,
        )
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
