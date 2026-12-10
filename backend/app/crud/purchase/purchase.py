from sqlmodel import Session, select
from app.models.purchase import Purchase
from app.schemas.purchase.purchase import PurchaseCreate, PurchaseUpdate
from sqlalchemy.orm import selectinload
from fastapi import HTTPException
from app.models.purchase_item import PurchaseItem
from app.models.purchase_payment import PurchasePayment
from app.models.warehouse_stock import WarehouseStock
from app.models.purchase_requests import PurchaseRequest
from app.models.system_configuration import SystemConfiguration
from app.models.user import User
from app.models.currency import Currency
from app.models.product import Product
from app.crud.purchase.purchase_payment import (
    calculate_purchase_payment,
    get_completed_purchase_payment_total,
)
from decimal import Decimal, ROUND_HALF_UP

from collections import defaultdict
from collections.abc import Sequence

from app.schemas.purchase.purchase_item import PurchaseItemCreate

def generate_invoice_no(session: Session) -> str:
    # Get the latest purchase
    last_purchase = session.exec(
        select(Purchase).order_by(Purchase.id.desc())
    ).first()

    if last_purchase is None:
        return "P001"

    # If previous invoice is P001 -> number = 1
    try:
        last_number = int(last_purchase.invoice_no.replace("P", ""))
    except:
        last_number = last_purchase.id

    return f"P{last_number + 1:03d}"

def _receipt_contributions(
    warehouse_id: int, items: Sequence[PurchaseItem | PurchaseItemCreate],
) -> dict[tuple[int, int], int]:
    contributions = defaultdict(int)
    for item in items:
        qty = item.qty
        if not qty.is_finite() or qty <= 0 or qty != qty.to_integral_value():
            raise HTTPException(
                409, f"Invalid receipt quantity {qty} for product {item.product_id} "
                f"in warehouse {warehouse_id}. Review the recorded units."
            )
        contributions[warehouse_id, item.product_id] += int(qty)
    return contributions


def _apply_receipt_delta(
    session: Session,
    old: dict[tuple[int, int], int],
    new: dict[tuple[int, int], int],
) -> None:
    changes = []
    for warehouse_id, product_id in sorted(old.keys() | new.keys()):
        key = warehouse_id, product_id
        rows = session.exec(
            select(WarehouseStock)
            .where(WarehouseStock.warehouse_id == warehouse_id,
                   WarehouseStock.product_id == product_id)
            .order_by(WarehouseStock.id)
            .with_for_update()
            .execution_options(populate_existing=True)
        ).all()
        pair = f"product {product_id} in warehouse {warehouse_id}"
        if not rows:
            if key in old:
                raise HTTPException(409, f"Cannot reverse receipt for {pair}: stock row is missing.")
            raise HTTPException(409, f"Cannot receive {pair}: the product is not assigned there.")
        if len(rows) > 1:
            raise HTTPException(409, f"Multiple stock rows for {pair}. Review the balances.")

        stock = rows[0]
        delta = new.get(key, 0) - old.get(key, 0)
        if delta < 0 and stock.qty < -delta:
            raise HTTPException(
                409, f"Cannot reverse {-delta} units of {pair}: "
                f"{stock.qty} available, {-delta - stock.qty} short."
            )
        changes.append((stock, delta))

    for stock, delta in changes:
        stock.qty += delta


def _locked_purchase(session: Session, purchase_id: int) -> Purchase:
    purchase = session.get(Purchase, purchase_id, with_for_update=True, populate_existing=True)
    if purchase is None:
        raise HTTPException(404, "Purchase not found")
    return purchase


def _locked_purchase_items(session: Session, purchase_id: int) -> Sequence[PurchaseItem]:
    return session.exec(
        select(PurchaseItem).where(PurchaseItem.purchase_id == purchase_id)
        .order_by(PurchaseItem.id).with_for_update().execution_options(populate_existing=True)
    ).all()


def create_purchase(session: Session, purchase: PurchaseCreate) -> Purchase:
    try:
        user = session.get(User, purchase.user_id)
        config = (
            session.get(SystemConfiguration, user.system_configuration_id)
            if user and user.system_configuration_id is not None else None
        )
        currency = session.get(Currency, config.default_currency_id) if config else None
        if currency is None:
            raise HTTPException(
                status_code=400,
                detail="The user's system configuration has no purchase currency.",
            )
        if purchase.expected_currency_id is not None:
            if purchase.expected_currency_id != currency.id:
                raise HTTPException(409, "Purchase currency changed. Reopen the purchase form.")
            precision = Decimal("1") if currency.code.upper() == "KHR" else Decimal("0.01")
            subtotal = Decimal("0")
            for item in purchase.items:
                product = session.get(Product, item.product_id)
                source = session.get(Currency, product.currency_id) if product else None
                if not source or not all(Decimal(str(c.exchange_rate)).is_finite() and c.exchange_rate > 0
                                         for c in (source, currency)):
                    raise HTTPException(400, "Invalid product currency or exchange rate.")
                amount = (item.cost_price * item.qty * Decimal(str(currency.exchange_rate))
                          / Decimal(str(source.exchange_rate))).quantize(precision, rounding=ROUND_HALF_UP)
                if amount != item.subtotal:
                    raise HTTPException(409, "Exchange rates changed. Reopen the purchase form.")
                subtotal += amount
            if subtotal != purchase.subtotal:
                raise HTTPException(400, "Purchase subtotal does not match converted items.")
        _apply_receipt_delta(session, {}, _receipt_contributions(purchase.warehouse_id, purchase.items))
        purchase_data = purchase.model_dump(exclude={"items", "expected_currency_id"})
        purchase_data.update(
            currency_id=currency.id,
            currency_code=currency.code,
            currency_symbol=currency.symbol,
        )
        if not purchase_data.get("invoice_no"):
            purchase_data["invoice_no"] = generate_invoice_no(session)
        purchase_data["initial_paid_amount"] = purchase_data["paid_amount"]

        db_purchase = Purchase(**purchase_data)
        session.add(db_purchase)
        session.flush()
        session.add_all(
            PurchaseItem(purchase_id=db_purchase.id, **item.model_dump())
            for item in purchase.items
        )
        session.commit()
    except Exception:
        session.rollback()
        raise
    session.refresh(db_purchase)
    return db_purchase

def get_all_purchases(session: Session):
    statement = (
        select(Purchase)
        .options(
            selectinload(Purchase.currency),
            selectinload(Purchase.user),
            selectinload(Purchase.supplier),
            selectinload(Purchase.warehouse),
            selectinload(Purchase.purchase_items)
            .selectinload(PurchaseItem.product)
        )
    )
    return session.exec(statement).all()

def get_purchase(session: Session, purchase_id: int):
    statement = (
        select(Purchase)
        .where(Purchase.id == purchase_id)
        .options(
            selectinload(Purchase.currency),
            selectinload(Purchase.user),
            selectinload(Purchase.supplier),
            selectinload(Purchase.warehouse),
            selectinload(Purchase.purchase_items)
            .selectinload(PurchaseItem.product)
        )
    )
    return session.exec(statement).first()

def get_recent_purchases(session: Session):
    statement = (
        select(Purchase)
        .options(
            selectinload(Purchase.currency),
            selectinload(Purchase.user),
            selectinload(Purchase.supplier),
            selectinload(Purchase.warehouse),
            selectinload(Purchase.purchase_items)
            .selectinload(PurchaseItem.product)
        )
        .order_by(Purchase.created_at.desc())
        .limit(10)
    )

    return session.exec(statement).all()

def update_purchase(
    session: Session, purchase_id: int, purchase: PurchaseUpdate,
) -> Purchase:
    try:
        db_purchase = _locked_purchase(session, purchase_id)
        old_warehouse_id = db_purchase.warehouse_id
        new_warehouse_id = (
            old_warehouse_id if purchase.warehouse_id is None else purchase.warehouse_id
        )
        if purchase.items is not None or new_warehouse_id != old_warehouse_id:
            old_items = _locked_purchase_items(session, purchase_id)
            new_items = old_items if purchase.items is None else purchase.items
            _apply_receipt_delta(
                session,
                _receipt_contributions(old_warehouse_id, old_items),
                _receipt_contributions(new_warehouse_id, new_items),
            )
            if purchase.items is not None:
                for item in old_items:
                    session.delete(item)
                session.flush()
                session.add_all(
                    PurchaseItem(purchase_id=purchase_id, **item.model_dump())
                    for item in purchase.items
                )

        db_purchase.sqlmodel_update(purchase.model_dump(
            include={
                "supplier_id", "warehouse_id", "invoice_no", "purchase_date",
                "subtotal", "tax_amount", "discount_amount", "total_amount",
                "paid_amount", "due_amount", "payment_status",
            },
            exclude_none=True,
        ))
        if purchase.paid_amount is not None:
            completed_payment_total = get_completed_purchase_payment_total(session, purchase_id)
            db_purchase.initial_paid_amount = max(
                purchase.paid_amount - completed_payment_total, Decimal("0"),
            )
        calculate_purchase_payment(session, purchase_id)
        session.commit()
    except Exception:
        session.rollback()
        raise
    session.refresh(db_purchase)
    return db_purchase

def is_purchase_use(session: Session, purchase_id: int):
    models = [
        WarehouseStock,
        PurchaseRequest,
        SystemConfiguration,
    ]
    for model in models:
        if hasattr(model, "purchase_id"):

            result = session.exec(
                select(model).where(
                    model.purchase_id == purchase_id
                )
            ).first()

            if result:
                return model.__name__
    return None

def delete_purchase(session: Session, purchase_id: int) -> dict:
    try:
        purchase = _locked_purchase(session, purchase_id)
        used_by = is_purchase_use(session, purchase_id)
        if used_by:
            raise HTTPException(400, f"Cannot delete purchase because it is used by {used_by}.")

        items = _locked_purchase_items(session, purchase_id)
        _apply_receipt_delta(session, _receipt_contributions(purchase.warehouse_id, items), {})
        payment_id = session.exec(
            select(PurchasePayment.id).where(PurchasePayment.purchase_id == purchase_id)
            .limit(1).with_for_update(read=True)
        ).first()
        if payment_id is not None:
            raise HTTPException(409, "This purchase has recorded payments. Review them before deleting the receipt.")
        session.delete(purchase)
        session.commit()
    except Exception:
        session.rollback()
        raise
    return {"message": "Purchase deleted successfully"}
