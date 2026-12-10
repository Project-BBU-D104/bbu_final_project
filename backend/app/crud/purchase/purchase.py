from sqlmodel import Session, select
from app.models.purchase import Purchase
from app.schemas.purchase.purchase import PurchaseCreate, PurchaseUpdate
from datetime import datetime, timezone
from sqlalchemy.orm import selectinload
from fastapi import HTTPException
from app.models.purchase_item import PurchaseItem
from app.models.warehouse_stock import WarehouseStock
from app.crud.warehouse.warehouse_stock import (
    increase_stock,
    check_product_in_warehouse,
)
from app.models.purchase_requests import PurchaseRequest
from app.models.system_configuration import SystemConfiguration
from app.models.user import User
from app.models.currency import Currency
from app.crud.purchase.purchase_payment import (
    calculate_purchase_payment,
    get_completed_purchase_payment_total,
)
from decimal import Decimal, ROUND_HALF_UP
from app.models.product import Product

from sqlalchemy import text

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

def create_purchase(session: Session, purchase: PurchaseCreate):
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

    # Insert purchase and get its ID
    session.flush()

    # Create purchase items
    for item in purchase.items:

        check_product_in_warehouse(
            session=session,
            warehouse_id=db_purchase.warehouse_id,
            product_id=item.product_id,
        )
        
        db_item = PurchaseItem(
            purchase_id=db_purchase.id,
            product_id=item.product_id,
            qty=item.qty,
            cost_price=item.cost_price,
            subtotal=item.subtotal,
        )

        session.add(db_item)

        increase_stock(
            session=session,
            warehouse_id=db_purchase.warehouse_id,
            product_id=item.product_id,
            qty=item.qty,
        )

    session.commit()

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
    session: Session,
    purchase_id: int,
    purchase: PurchaseUpdate
):
    db_purchase = session.get(Purchase, purchase_id)

    if not db_purchase:
        raise HTTPException(
            status_code=404,
            detail="Purchase not found"
        )

    # Save old warehouse before updating
    old_warehouse_id = db_purchase.warehouse_id

    if purchase.supplier_id is not None:
        db_purchase.supplier_id = purchase.supplier_id

    if purchase.warehouse_id is not None:
        db_purchase.warehouse_id = purchase.warehouse_id

    new_warehouse_id = db_purchase.warehouse_id

    if purchase.invoice_no is not None:
        db_purchase.invoice_no = purchase.invoice_no

    if purchase.purchase_date is not None:
        db_purchase.purchase_date = purchase.purchase_date

    if purchase.subtotal is not None:
        db_purchase.subtotal = purchase.subtotal

    if purchase.tax_amount is not None:
        db_purchase.tax_amount = purchase.tax_amount

    if purchase.discount_amount is not None:
        db_purchase.discount_amount = purchase.discount_amount

    if purchase.total_amount is not None:
        db_purchase.total_amount = purchase.total_amount

    if purchase.paid_amount is not None:
        db_purchase.paid_amount = purchase.paid_amount
        completed_payment_total = get_completed_purchase_payment_total(
            session,
            purchase_id,
        )
        db_purchase.initial_paid_amount = max(
            Decimal(str(purchase.paid_amount)) - completed_payment_total,
            Decimal("0"),
        )

    if purchase.due_amount is not None:
        db_purchase.due_amount = purchase.due_amount

    if purchase.payment_status is not None:
        db_purchase.payment_status = purchase.payment_status

    if purchase.items is not None:

        old_items = session.exec(
            select(PurchaseItem).where(
                PurchaseItem.purchase_id == purchase_id
            )
        ).all()

        # Remove stock from old warehouse
        for old in old_items:

            stock = session.exec(
                select(WarehouseStock).where(
                    WarehouseStock.warehouse_id == old_warehouse_id,
                    WarehouseStock.product_id == old.product_id
                )
            ).first()

            if stock:
                stock.qty -= old.qty

            session.delete(old)

        session.flush()

        # Add new items and stock to new warehouse
        for item in purchase.items:

            check_product_in_warehouse(
                session=session,
                warehouse_id=new_warehouse_id,
                product_id=item.product_id,
            )

            new_item = PurchaseItem(
                purchase_id=db_purchase.id,
                product_id=item.product_id,
                qty=item.qty,
                cost_price=item.cost_price,
                subtotal=item.subtotal,
            )

            session.add(new_item)

            increase_stock(
                session=session,
                warehouse_id=new_warehouse_id,
                product_id=item.product_id,
                qty=item.qty,
            )

    db_purchase.updated_at = datetime.now(timezone.utc)

    session.add(db_purchase)
    calculate_purchase_payment(session, purchase_id)
    session.commit()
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

def delete_purchase(session: Session, purchase_id: int):

    purchase = session.get(Purchase, purchase_id)

    if not purchase:
        raise HTTPException(status_code=404, detail="Purchase not found")

    used_by = is_purchase_use(session, purchase_id)
    if used_by:
        raise HTTPException(
            status_code=400,
            detail=f"Cannot delete purchase because it is used by {used_by}."
        )
    
    # Reverse stock
    items = session.exec(
        select(PurchaseItem).where(PurchaseItem.purchase_id == purchase.id)
    ).all()

    for item in items:
        stock = session.exec(
            select(WarehouseStock).where(
                WarehouseStock.warehouse_id == purchase.warehouse_id,
                WarehouseStock.product_id == item.product_id
            )
        ).first()
        if stock:
            stock.qty -= item.qty
        # Delete purchase item
        session.delete(item)
    # Delete purchase
    session.delete(purchase)
    session.commit()

    return {"message": "Purchase deleted successfully"}
