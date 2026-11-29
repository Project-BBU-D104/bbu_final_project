from fastapi import HTTPException
from sqlmodel import Session, select
from app.models.purchase_payment import PurchasePayment
from app.schemas.purchase.purchase_payment import PurchasePaymentCreate, PurchasePaymentUpdate
from datetime import datetime, timezone
from decimal import Decimal
from app.models.purchase import Purchase
from app.models.purchase_item import PurchaseItem
from app.models.product import Product
from sqlalchemy.orm import selectinload


def _purchase_payment_options():
    """Load every relation required by PurchasePaymentRead."""
    return (
        selectinload(PurchasePayment.supplier),
        selectinload(PurchasePayment.payment_type),
        selectinload(PurchasePayment.currency),
        selectinload(PurchasePayment.purchase).selectinload(Purchase.user),
        selectinload(PurchasePayment.purchase).selectinload(Purchase.supplier),
        selectinload(PurchasePayment.purchase).selectinload(Purchase.warehouse),
        selectinload(PurchasePayment.purchase).selectinload(Purchase.currency),
        selectinload(PurchasePayment.purchase)
        .selectinload(Purchase.purchase_items)
        .selectinload(PurchaseItem.product).selectinload(Product.unit),
    )


def lock_purchase(session: Session, purchase_id: int) -> Purchase:
    purchase = session.get(Purchase, purchase_id, with_for_update=True, populate_existing=True)
    if purchase is None:
        raise HTTPException(404, "Purchase not found.")
    return purchase


def _settlement_total(
    session: Session, purchase: Purchase, *, currency_id: int | None = None,
) -> Decimal:
    if purchase.currency_id is None:
        raise HTTPException(409, "Invoice currency is unrecorded. Reconcile the purchase before editing.")
    if currency_id is not None and currency_id != purchase.currency_id:
        raise HTTPException(409, f"Payment currency must match invoice currency ({purchase.currency.code}).")

    payments = session.exec(
        select(PurchasePayment.currency_id, PurchasePayment.amount, PurchasePayment.status)
        .where(PurchasePayment.purchase_id == purchase.id)
        .with_for_update(read=True)
    ).all()
    if any(recorded_id != purchase.currency_id for recorded_id, _, _ in payments):
        raise HTTPException(409, "Recorded payment currencies conflict. Reconcile the purchase before editing.")
    return sum(
        (
            Decimal(str(amount))
            for _, amount, status in payments
            if (status or "").strip().lower() == "completed"
        ),
        Decimal("0"),
    )


def get_completed_purchase_payment_total(session: Session, purchase_id: int) -> Decimal:
    return _settlement_total(session, lock_purchase(session, purchase_id))


def calculate_purchase_payment(session: Session, purchase_id: int):
    session.flush()
    purchase = lock_purchase(session, purchase_id)

    # Include the amount paid when the purchase was created plus later payments.
    paid_amount = (
        Decimal(str(purchase.initial_paid_amount or 0))
        + _settlement_total(session, purchase)
    )

    total_amount = Decimal(str(purchase.total_amount))

    # Calculate due amount
    due_amount = max(
        total_amount - paid_amount,
        Decimal("0"),
    )

    # Update purchase
    purchase.paid_amount = paid_amount
    purchase.due_amount = due_amount

    if paid_amount <= 0:
        purchase.payment_status = "unpaid"
    elif paid_amount >= total_amount:
        purchase.payment_status = "paid"
    else:
        purchase.payment_status = "partial"

    purchase.updated_at = datetime.now(timezone.utc)

    session.add(purchase)


def generate_payment_no(session: Session) -> str:
    last_payment = session.exec(
        select(PurchasePayment)
        .order_by(PurchasePayment.id.desc())
    ).first()

    if last_payment is None:
        return "PY001"

    try:
        last_number = int(
            last_payment.payment_no.removeprefix("PY")
        )
    except (ValueError, AttributeError):
        last_number = last_payment.id

    return f"PY{last_number + 1:03d}"


def create_purchase_payment(
    session: Session,
    purchase_payment: PurchasePaymentCreate,
):
    try:
        purchase = lock_purchase(session, purchase_payment.purchase_id)
        _settlement_total(session, purchase, currency_id=purchase_payment.currency_id)
        payment_data = purchase_payment.model_dump(
            exclude_none=True,
            exclude={"payment_no"},
        )
        payment_data["payment_no"] = generate_payment_no(session)
        db_payment = PurchasePayment(**payment_data)
        session.add(db_payment)
        calculate_purchase_payment(session, purchase.id)
        session.commit()
    except Exception:
        session.rollback()
        raise
    session.refresh(db_payment)
    return db_payment

def get_all_purchase_payment(session: Session):
    return session.exec(
        select(PurchasePayment).options(*_purchase_payment_options())
    ).all()

def get_purchase_payment(session: Session, purchase_payment_id: int):
    return session.exec(
        select(PurchasePayment)
        .where(PurchasePayment.id == purchase_payment_id)
        .options(*_purchase_payment_options())
    ).first()

def _lock_payment_and_purchases(
    session: Session, payment_id: int, destination_id: int | None = None,
) -> tuple[PurchasePayment, dict[int, Purchase]]:
    source_id = session.exec(
        select(PurchasePayment.purchase_id).where(PurchasePayment.id == payment_id)
    ).first()
    if source_id is None:
        raise HTTPException(404, "Purchase Payment not found.")

    # Lock invoices before any payment rows, including those read during recalculation.
    purchase_ids = {source_id}
    if destination_id is not None:
        purchase_ids.add(destination_id)
    purchases = {invoice_id: lock_purchase(session, invoice_id) for invoice_id in sorted(purchase_ids)}
    payment = session.get(PurchasePayment, payment_id, with_for_update=True, populate_existing=True)
    if payment is None:
        raise HTTPException(404, "Purchase Payment not found.")
    if payment.purchase_id != source_id:
        raise HTTPException(409, "This payment moved to another invoice. Reload it and try again.")
    return payment, purchases


def update_purchase_payment(session: Session, purchase_payment_id: int, purchase_payment: PurchasePaymentUpdate):
    try:
        payment, purchases = _lock_payment_and_purchases(
            session, purchase_payment_id, purchase_payment.purchase_id,
        )
        changes = purchase_payment.model_dump(exclude_none=True, exclude={"updated_at"})
        destination_id = changes.get("purchase_id", payment.purchase_id)
        currency_id = changes.get("currency_id", payment.currency_id)
        for purchase in purchases.values():
            _settlement_total(
                session, purchase, currency_id=currency_id if purchase.id == destination_id else None,
            )
        payment.sqlmodel_update(changes)
        payment.updated_at = datetime.now(timezone.utc)
        for purchase_id in purchases:
            calculate_purchase_payment(session, purchase_id)
        session.commit()
    except Exception:
        session.rollback()
        raise
    session.refresh(payment)
    return payment


def delete_purchase_payment(session: Session, purchase_payment_id: int):
    try:
        payment, purchases = _lock_payment_and_purchases(session, purchase_payment_id)
        _settlement_total(session, purchases[payment.purchase_id])
        session.delete(payment)
        calculate_purchase_payment(session, payment.purchase_id)
        session.commit()
    except Exception:
        session.rollback()
        raise
    return {
        "message": "Purchase Payment deleted successfully",
        "purchase_payment": payment,
    }
