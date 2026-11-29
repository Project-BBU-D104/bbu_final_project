from datetime import datetime, timezone
from decimal import Decimal

import pytest
from fastapi import HTTPException
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlmodel import select
from sqlalchemy import event

from app.crud.product.product import create_product
from app.crud.sale.sale import create_sale, create_sale_checkout, update_sale, delete_sale
from app.models.sale_payment import SalePayment
from app.models.customer import Customer
from app.models.sale import Sale
from app.models.role import Role
from app.models.user import User
from app.models.warehouse_stock import WarehouseStock
from app.schemas.product.product import ProductCreate
from app.schemas.sale.sale import SaleCheckoutCreate, SaleCreate, SaleUpdate
from app.schemas.sale.sale_item import SaleItemCreate


def make_user(session):
    role = Role(name="Cashier")
    session.add(role)
    session.commit()
    session.refresh(role)
    user = User(
        name="Cashier", email="cashier@example.com", password="x",
        role_id=role.id, phone=None, photo=None, is_active=True,
    )
    session.add(user)
    session.commit()
    session.refresh(user)
    return user


def make_customer(session):
    customer = Customer(name="Walk-in")
    session.add(customer)
    session.commit()
    session.refresh(customer)
    return customer


def make_stocked_product(session, seed, qty, name="Coke", barcode="123"):
    product = create_product(session, ProductCreate(
        category_id=seed["category"].id,
        unit_id=seed["unit"].id,
        currency_id=seed["currency"].id,
        name=name, barcode=barcode, photo="",
        cost_price=Decimal("1.00"), sale_price=Decimal("2.00"),
        warehouse_id=seed["warehouse_a"].id,
    ))
    stock = session.exec(
        select(WarehouseStock).where(WarehouseStock.product_id == product.id)
    ).one()
    stock.qty = qty
    session.add(stock)
    session.commit()
    return product


def stock_qty(session, product_id, warehouse_id):
    return session.exec(
        select(WarehouseStock).where(
            WarehouseStock.product_id == product_id,
            WarehouseStock.warehouse_id == warehouse_id,
        )
    ).one().qty


def sale_payload(user_id, customer_id, product_id, qty, warehouse_id=None):
    return SaleCreate(
        user_id=user_id, customer_id=customer_id,
        sale_date=datetime.now(timezone.utc),
        status="completed", payment_method="Cash",
        sale_items=[SaleItemCreate(product_id=product_id, qty=qty, warehouse_id=warehouse_id)],
    )


def test_sale_deducts_warehouse_stock(session, seed):
    user, customer = make_user(session), make_customer(session)
    product = make_stocked_product(session, seed, qty=10)

    sale = create_sale(session, sale_payload(user.id, customer.id, product.id, 3))

    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 7
    assert sale.sale_items[0].warehouse_id == seed["warehouse_a"].id
    assert sale.subtotal == Decimal("6.00")          # 3 x sale_price 2.00
    assert sale.total_amount == Decimal("6.00")
    assert sale.payment_status == "unpaid"
    assert sale.invoice_no.startswith("SALE-")


def test_checkout_saves_sale_payment_and_stock_together(session, seed):
    user, customer = make_user(session), make_customer(session)
    product = make_stocked_product(session, seed, qty=10)
    sale = sale_payload(user.id, customer.id, product.id, 3)

    result = create_sale_checkout(
        session, SaleCheckoutCreate(**sale.model_dump(), reference_no="PAY-1")
    )

    saved = session.get(Sale, result["id"])
    payment = session.exec(select(SalePayment)).one()
    assert payment.sale_id == saved.id
    assert payment.amount == Decimal("6.00")
    assert payment.reference_no == "PAY-1"
    assert saved.paid_amount == Decimal("6.00")
    assert saved.due_amount == Decimal("0.00")
    assert saved.payment_status == "paid"
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 7


def test_checkout_endpoint_returns_paid_sale(session, seed, monkeypatch):
    from app.routes.sale import sale as sale_routes
    from database import get_session

    user, customer = make_user(session), make_customer(session)
    product = make_stocked_product(session, seed, qty=10)
    app = FastAPI()
    app.include_router(sale_routes.router)
    app.dependency_overrides[get_session] = lambda: session
    app.dependency_overrides[sale_routes.get_current_user] = lambda: user

    async def clear_caches():
        pass

    monkeypatch.setattr(sale_routes, "_clear_sale_caches", clear_caches)
    payload = sale_payload(user.id, customer.id, product.id, 3).model_dump(mode="json")
    payload["reference_no"] = "PAY-HTTP"
    response = TestClient(app).post("/sale/checkout/", json=payload)

    assert response.status_code == 200
    assert Decimal(str(response.json()["total_amount"])) == Decimal("6.00")
    assert session.exec(select(SalePayment)).one().reference_no == "PAY-HTTP"


def test_checkout_rolls_back_sale_and_stock_if_payment_fails(session, seed):
    user, customer = make_user(session), make_customer(session)
    product = make_stocked_product(session, seed, qty=10)
    sale = sale_payload(user.id, customer.id, product.id, 3)

    def fail_payment(db_session, *_):
        if any(isinstance(row, SalePayment) for row in db_session.new):
            raise RuntimeError("payment write failed")

    event.listen(session, "before_flush", fail_payment)
    try:
        with pytest.raises(RuntimeError, match="payment write failed"):
            create_sale_checkout(
                session, SaleCheckoutCreate(**sale.model_dump(), reference_no="PAY-1")
            )
    finally:
        event.remove(session, "before_flush", fail_payment)

    assert session.exec(select(Sale)).all() == []
    assert session.exec(select(SalePayment)).all() == []
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 10


def test_overselling_is_rejected_and_nothing_is_saved(session, seed):
    user, customer = make_user(session), make_customer(session)
    product = make_stocked_product(session, seed, qty=10)

    with pytest.raises(HTTPException) as error:
        create_sale(session, sale_payload(user.id, customer.id, product.id, 11))

    assert error.value.status_code == 400
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 10
    assert session.exec(select(Sale)).all() == []


def test_selling_product_with_no_stock_row_is_rejected(session, seed):
    user, customer = make_user(session), make_customer(session)
    product = create_product(session, ProductCreate(
        category_id=seed["category"].id, unit_id=seed["unit"].id,
        currency_id=seed["currency"].id, name="Ghost", barcode="999",
        photo="", cost_price=Decimal("1.00"), sale_price=Decimal("2.00"),
        # no warehouse_id -> no WarehouseStock row
    ))

    with pytest.raises(HTTPException) as error:
        create_sale(session, sale_payload(user.id, customer.id, product.id, 1))

    assert error.value.status_code == 400
    assert session.exec(select(Sale)).all() == []


from app.crud.purchase.purchase import create_purchase, delete_purchase, update_purchase
from app.crud.purchase.purchase_payment import create_purchase_payment
from app.crud.warehouse.warehouse_stock import get_stock_by_product_and_warehouse
from app.models.payment_type import PaymentType
from app.models.purchase import Purchase
from app.models.purchase_item import PurchaseItem
from app.models.purchase_payment import PurchasePayment
from app.models.supplier import Supplier
from app.schemas.purchase.purchase import PurchaseCreate, PurchaseUpdate
from app.schemas.purchase.purchase_item import PurchaseItemCreate
from app.schemas.purchase.purchase_payment import PurchasePaymentCreate


def make_supplier(session):
    supplier = Supplier(
        name="Dara", phone="012345678", email="dara@example.com",
        map="", address="Phnom Penh", status=True,
    )
    session.add(supplier)
    session.commit()
    session.refresh(supplier)
    return supplier


def purchase_payload(seed, user, supplier, product, qty, total="100.00", items=None):
    return dict(
        user_id=user.id, supplier_id=supplier.id,
        warehouse_id=seed["warehouse_a"].id, currency_id=seed["currency"].id,
        purchase_date=datetime.now(timezone.utc),
        subtotal=Decimal(total), tax_amount=Decimal("0.00"),
        discount_amount=Decimal("0.00"), total_amount=Decimal(total),
        paid_amount=Decimal("0.00"), due_amount=Decimal(total),
        items=[receipt_line(product, qty)] if items is None else items,
    )


def make_purchase(session, seed, user, supplier, product, qty, total="100.00", items=None):
    return create_purchase(session, PurchaseCreate(
        **purchase_payload(seed, user, supplier, product, qty, total, items)
    ))


def test_purchase_records_currency(session, seed, receipt_setup):
    from app.crud.purchase.purchase import get_purchase
    from app.crud.purchase.purchase_payment import get_purchase_payment
    from app.models.currency import Currency
    from app.schemas.purchase.purchase import PurchaseRead
    from app.schemas.purchase.purchase_payment import PurchasePaymentRead

    user, supplier, product, _, _ = receipt_setup
    khr = Currency(name="Riel", code="KHR", symbol="KHR", exchange_rate=4100, is_default=True)
    session.add(khr)
    session.commit()
    khr_id, usd_id = khr.id, seed["currency"].id
    payload = purchase_payload(seed, user, supplier, product, 5)
    invoice = create_purchase(session, PurchaseCreate(**(payload | {"currency_id": khr_id})))
    invoice_id = invoice.id
    seed["currency"].is_default = True
    khr.is_default = khr.status = False
    session.commit()

    for invalid in (usd_id, None):
        with pytest.raises(HTTPException) as exc:
            update_purchase(session, invoice_id, PurchaseUpdate(currency_id=invalid, invoice_no="changed"))
        assert exc.value.status_code == 409
        assert session.get(Purchase, invoice_id).invoice_no != "changed"

    payment = pay_receipt(session, seed | {"currency": khr}, invoice, supplier)
    session.expire_all()
    loaded_invoice = get_purchase(session, invoice_id)
    loaded_payment = get_purchase_payment(session, payment.id)
    session.expunge_all()
    assert PurchaseRead.model_validate(loaded_invoice).currency.code == "KHR"
    assert PurchasePaymentRead.model_validate(loaded_payment).purchase.currency.code == "KHR"


def test_purchase_requires_active_currency_before_receiving(session, seed, receipt_setup):
    from pydantic import ValidationError

    user, supplier, product, warehouse_id, _ = receipt_setup
    payload = purchase_payload(seed, user, supplier, product, 5)
    currency_id = payload.pop("currency_id")
    with pytest.raises(ValidationError):
        PurchaseCreate(**payload)
    seed["currency"].status = False
    session.commit()
    for invalid in (currency_id, 999):
        with pytest.raises(HTTPException):
            create_purchase(session, PurchaseCreate(**payload, currency_id=invalid))
    assert stock_qty(session, product.id, warehouse_id) == 0


def test_referenced_purchase_currency_keeps_code(session, seed, receipt_setup):
    from app.crud.currency.currency import delete_currency, update_currency
    from app.schemas.currency.currency import CurrencyUpdate

    user, supplier, product, _, _ = receipt_setup
    make_purchase(session, seed, user, supplier, product, 5)
    currency_id = seed["currency"].id
    for mutate in (
        lambda: update_currency(session, currency_id, CurrencyUpdate(code="EUR")),
        lambda: delete_currency(session, currency_id),
    ):
        with pytest.raises(HTTPException) as exc:
            mutate()
        assert exc.value.status_code == 409
    assert update_currency(session, currency_id, CurrencyUpdate(status=False, is_default=True)).code == "USD"


def receipt_line(product, qty):
    return PurchaseItemCreate(product_id=product.id, cost_price=1, qty=qty, subtotal=qty)


@pytest.fixture
def receipt_setup(session, seed):
    user, supplier = make_user(session), make_supplier(session)
    product = make_stocked_product(session, seed, qty=0)
    return user, supplier, product, seed["warehouse_a"].id, seed["warehouse_b"].id


def receipt_lines(purchase):
    return [(line.id, line.qty) for line in sorted(purchase.purchase_items, key=lambda line: line.id)]


def pay_receipt(session, seed, purchase, supplier):
    return create_purchase_payment(session, PurchasePaymentCreate(
        payment_no="PP-1", purchase_id=purchase.id, supplier_id=supplier.id,
        payment_type_id=make_payment_type(session).id, currency_id=seed["currency"].id,
        amount=40, payment_date=datetime.now(timezone.utc),
    ))


@pytest.fixture
def supplier_ledger(session, seed, receipt_setup):
    from app.models.currency import Currency

    user, supplier, product, _, _ = receipt_setup
    khr = Currency(name="Riel", code="KHR", symbol="KHR", exchange_rate=4100)
    session.add(khr)
    session.commit()
    khr_id, usd_id = khr.id, seed["currency"].id
    method_id = make_payment_type(session).id

    def invoice(currency_id=khr_id):
        data = purchase_payload(seed, user, supplier, product, 5, total="40000")
        return create_purchase(session, PurchaseCreate(**(data | {
            "currency_id": currency_id, "paid_amount": 4000, "due_amount": 36000,
            "payment_status": "partial",
        }))).id

    def tender(invoice_id, amount, currency_id=khr_id, status="completed"):
        return PurchasePaymentCreate(
            payment_no="PP", purchase_id=invoice_id, supplier_id=supplier.id,
            payment_type_id=method_id, currency_id=currency_id, amount=amount,
            payment_date=datetime.now(timezone.utc), status=status,
        )

    return invoice, tender, usd_id


def _supplier_balance(session, invoice_id):
    session.expire_all()
    invoice = session.get(Purchase, invoice_id)
    return invoice.paid_amount, invoice.due_amount, invoice.payment_status


@pytest.mark.parametrize("status", ["completed", "pending"])
def test_reject_usd_for_khr(session, supplier_ledger, status):
    invoice, tender, usd_id = supplier_ledger
    invoice_id = invoice()
    with pytest.raises(HTTPException) as exc:
        create_purchase_payment(session, tender(invoice_id, 1, usd_id, status))
    assert exc.value.status_code == 409
    assert session.exec(select(PurchasePayment)).all() == []
    assert _supplier_balance(session, invoice_id) == (4000, 36000, "partial")


def test_recalculate_khr_history(session, supplier_ledger):
    from app.crud.purchase.purchase_payment import delete_purchase_payment, update_purchase_payment
    from app.schemas.purchase.purchase_payment import PurchasePaymentUpdate

    invoice, tender, _ = supplier_ledger
    invoice_id = invoice()
    payment_id = create_purchase_payment(session, tender(invoice_id, 12000, status="pending")).id
    assert _supplier_balance(session, invoice_id) == (4000, 36000, "partial")
    update_purchase_payment(session, payment_id, PurchasePaymentUpdate(status=" COMPLETED "))
    assert _supplier_balance(session, invoice_id) == (16000, 24000, "partial")
    delete_purchase_payment(session, payment_id)
    assert _supplier_balance(session, invoice_id) == (4000, 36000, "partial")
    create_purchase_payment(session, tender(invoice_id, 36000))
    assert _supplier_balance(session, invoice_id) == (40000, 0, "paid")


def test_payment_update_validates_effective_pair(session, supplier_ledger):
    from app.crud.purchase.purchase_payment import update_purchase_payment
    from app.schemas.purchase.purchase_payment import PurchasePaymentUpdate

    invoice, tender, usd_id = supplier_ledger
    source, other_khr, usd = invoice(), invoice(), invoice(usd_id)
    request = tender(source, 1000)
    payment_id = create_purchase_payment(session, request).id
    for patch in (
        PurchasePaymentUpdate(currency_id=usd_id), PurchasePaymentUpdate(purchase_id=usd)
    ):
        with pytest.raises(HTTPException) as exc:
            update_purchase_payment(session, payment_id, patch)
        assert exc.value.status_code == 409
        assert _supplier_balance(session, source) == (5000, 35000, "partial")
        assert _supplier_balance(session, usd) == (4000, 36000, "partial")
        row = session.get(PurchasePayment, payment_id)
        assert (row.purchase_id, row.currency_id) == (source, request.currency_id)

    update_purchase_payment(session, payment_id, PurchasePaymentUpdate(purchase_id=other_khr))
    assert _supplier_balance(session, source) == (4000, 36000, "partial")
    assert _supplier_balance(session, other_khr) == (5000, 35000, "partial")


@pytest.mark.parametrize("unresolved", [True, False])
def test_unresolved_or_inconsistent_history_is_preserved(session, supplier_ledger, unresolved):
    from app.crud.purchase.purchase_payment import (
        calculate_purchase_payment, delete_purchase_payment, update_purchase_payment,
    )
    from app.schemas.purchase.purchase_payment import PurchasePaymentUpdate

    invoice, tender, usd_id = supplier_ledger
    invoice_id = invoice()
    if unresolved:
        session.get(Purchase, invoice_id).currency_id = None
    row = PurchasePayment(**tender(invoice_id, 1, usd_id).model_dump(exclude_none=True))
    session.add(row)
    session.commit()
    payment_id = row.id
    for mutate in (
        lambda: create_purchase_payment(session, tender(invoice_id, 1000)),
        lambda: update_purchase_payment(session, payment_id, PurchasePaymentUpdate(amount=10)),
        lambda: delete_purchase_payment(session, payment_id),
        lambda: update_purchase(session, invoice_id, PurchaseUpdate(total_amount=50000)),
        lambda: calculate_purchase_payment(session, invoice_id),
    ):
        with pytest.raises(HTTPException) as exc:
            mutate()
        assert exc.value.status_code == 409
        session.rollback()
        assert _supplier_balance(session, invoice_id) == (4000, 36000, "partial")
        saved = session.exec(select(PurchasePayment)).one()
        assert (saved.id, saved.amount, saved.currency_id) == (payment_id, 1, usd_id)


def test_consumed_receipt_cannot_be_deleted(session, seed, receipt_setup):
    user, supplier, product, a, _ = receipt_setup
    purchase = make_purchase(session, seed, user, supplier, product, 10)
    payment_id = pay_receipt(session, seed, purchase, supplier).id
    purchase_id, invoice_no, lines = purchase.id, purchase.invoice_no, receipt_lines(purchase)
    sale_id = create_sale(
        session, sale_payload(user.id, make_customer(session).id, product.id, 8, a)
    ).id

    for _ in range(2):
        with pytest.raises(HTTPException) as error:
            delete_purchase(session, purchase_id)
        assert error.value.status_code == 409
        assert error.value.detail == (
            f"Cannot reverse 10 units of product {product.id} in warehouse {a}: "
            "2 available, 8 short."
        )
        session.expire_all()
        saved = session.get(Purchase, purchase_id)
        assert (saved.invoice_no, receipt_lines(saved), saved.paid_amount) == (invoice_no, lines, 40)
        assert session.get(PurchasePayment, payment_id).purchase_id == purchase_id
        assert session.get(Sale, sale_id).sale_items[0].qty == 8
        assert stock_qty(session, product.id, a) == 2


def test_receipt_edit_uses_combined_net_delta(session, seed, receipt_setup):
    user, supplier, product, a, _ = receipt_setup
    purchase_id = make_purchase(session, seed, user, supplier, product, 10,
                                items=[receipt_line(product, 6), receipt_line(product, 4)]).id
    create_sale(session, sale_payload(user.id, make_customer(session).id, product.id, 8, a))

    for quantities, remaining in [([5, 5], 2), ([4, 5], 1)]:
        saved = update_purchase(session, purchase_id, PurchaseUpdate(
            items=[receipt_line(product, qty) for qty in quantities],
        ))
        assert stock_qty(session, product.id, a) == remaining
        assert [qty for _, qty in receipt_lines(saved)] == quantities
    lines = receipt_lines(saved)
    with pytest.raises(HTTPException) as error:
        update_purchase(session, purchase_id, PurchaseUpdate(items=[receipt_line(product, 7)]))
    assert error.value.status_code == 409
    session.expire_all()
    assert receipt_lines(session.get(Purchase, purchase_id)) == lines
    assert stock_qty(session, product.id, a) == 1


def test_receipt_failure_preserves_other_lines_and_header(session, seed, receipt_setup):
    user, supplier, product, a, _ = receipt_setup
    second = make_stocked_product(session, seed, 0, name="Tea", barcode="456")
    purchase = make_purchase(session, seed, user, supplier, product, 10,
                             items=[receipt_line(product, 10), receipt_line(second, 10)])
    payment_id = pay_receipt(session, seed, purchase, supplier).id
    purchase_id, invoice_no, lines = purchase.id, purchase.invoice_no, receipt_lines(purchase)
    create_sale(session, sale_payload(user.id, make_customer(session).id, second.id, 8, a))

    with pytest.raises(HTTPException) as error:
        update_purchase(session, purchase_id, PurchaseUpdate(
            invoice_no="rejected", paid_amount=80,
            items=[receipt_line(product, 12), receipt_line(second, 7)],
        ))
    assert error.value.status_code == 409
    for _ in range(2):
        session.expire_all()
        saved = session.get(Purchase, purchase_id)
        assert (saved.invoice_no, saved.paid_amount, saved.due_amount) == (invoice_no, 40, 60)
        assert receipt_lines(saved) == lines
        assert session.get(PurchasePayment, payment_id).amount == 40
        assert (stock_qty(session, product.id, a), stock_qty(session, second.id, a)) == (10, 2)
        session.add(Customer(name="Unrelated"))
        session.commit()


@pytest.mark.parametrize("replace_items", [False, True])
@pytest.mark.parametrize("consumed", [False, True])
def test_receipt_warehouse_change_uses_original_lines(session, seed, receipt_setup,
                                                     replace_items, consumed):
    user, supplier, product, a, b = receipt_setup
    purchase = make_purchase(session, seed, user, supplier, product, 10)
    purchase_id, lines = purchase.id, receipt_lines(purchase)
    saved = update_purchase(session, purchase_id, PurchaseUpdate(invoice_no="renamed", warehouse_id=a))
    assert receipt_lines(saved) == lines
    session.add(WarehouseStock(product_id=product.id, warehouse_id=b, qty=20 if consumed else 0))
    session.commit()
    update = PurchaseUpdate(warehouse_id=b, items=[receipt_line(product, 10)] if replace_items else None)
    if consumed:
        create_sale(session, sale_payload(user.id, make_customer(session).id, product.id, 8, a))
        with pytest.raises(HTTPException) as error:
            update_purchase(session, purchase_id, update)
        assert error.value.status_code == 409
    else:
        update_purchase(session, purchase_id, update)
    session.expire_all()
    saved = session.get(Purchase, purchase_id)
    assert saved.warehouse_id == (a if consumed else b)
    assert (stock_qty(session, product.id, a), stock_qty(session, product.id, b)) == (
        (2, 20) if consumed else (0, 10)
    )
    if consumed or not replace_items:
        assert receipt_lines(saved) == lines


@pytest.mark.parametrize("problem", ["unassigned", "missing", "duplicate", "fractional"])
def test_receipt_reversal_requires_valid_recorded_units_and_balance(session, seed, receipt_setup, problem):
    user, supplier, product, a, b = receipt_setup
    purchase = make_purchase(session, seed, user, supplier, product, Decimal("10.00"))
    product_id, purchase_id = product.id, purchase.id
    stock = session.exec(select(WarehouseStock)).one()
    if problem == "missing":
        session.delete(stock)
    elif problem == "duplicate":
        session.add(WarehouseStock(product_id=product_id, warehouse_id=a, qty=1))
    elif problem == "fractional":
        session.add(PurchaseItem(purchase_id=purchase_id, product_id=product_id,
                                 qty=Decimal("1.50"), cost_price=1, subtotal=Decimal("1.50")))
    session.commit()
    lines = receipt_lines(purchase)
    stock_before = [(row.id, row.qty) for row in session.exec(select(WarehouseStock).order_by(WarehouseStock.id))]

    with pytest.raises(HTTPException) as error:
        if problem == "unassigned":
            update_purchase(session, purchase_id, PurchaseUpdate(warehouse_id=b))
        else:
            delete_purchase(session, purchase_id)
    assert error.value.status_code == 409
    assert f"product {product_id}" in error.value.detail
    assert f"warehouse {b if problem == 'unassigned' else a}" in error.value.detail
    session.expire_all()
    assert receipt_lines(session.get(Purchase, purchase_id)) == lines
    assert [(row.id, row.qty) for row in session.exec(select(WarehouseStock).order_by(WarehouseStock.id))] == stock_before


@pytest.mark.parametrize("qty", [0, -1, Decimal("1.50")])
def test_purchase_quantity_must_be_positive_whole_units(session, seed, receipt_setup, qty):
    user, supplier, product, _, _ = receipt_setup
    with pytest.raises(ValidationError):
        make_purchase(session, seed, user, supplier, product, qty)
    with pytest.raises(ValidationError):
        PurchaseUpdate(items=[dict(product_id=product.id, cost_price=1, qty=qty, subtotal=qty)])


@pytest.mark.parametrize("delete", [False, True])
def test_receipt_can_reverse_ten_available_units(session, seed, receipt_setup, delete):
    user, supplier, product, a, _ = receipt_setup
    purchase_id = make_purchase(session, seed, user, supplier, product, Decimal("10.00")).id
    if delete:
        delete_purchase(session, purchase_id)
        with pytest.raises(HTTPException) as error:
            delete_purchase(session, purchase_id)
        assert error.value.status_code == 404
    else:
        assert update_purchase(session, purchase_id, PurchaseUpdate(items=[])).purchase_items == []
    assert stock_qty(session, product.id, a) == 0


def test_receipt_cannot_clear_consumed_lines(session, seed, receipt_setup):
    user, supplier, product, a, _ = receipt_setup
    purchase_id = make_purchase(session, seed, user, supplier, product, 10).id
    create_sale(session, sale_payload(user.id, make_customer(session).id, product.id, 8, a))
    with pytest.raises(HTTPException) as error:
        update_purchase(session, purchase_id, PurchaseUpdate(items=[]))
    assert error.value.status_code == 409
    assert stock_qty(session, product.id, a) == 2


def test_receipt_with_linked_payment_returns_conflict(session, seed, receipt_setup):
    user, supplier, product, a, _ = receipt_setup
    purchase = make_purchase(session, seed, user, supplier, product, 10)
    payment_id = pay_receipt(session, seed, purchase, supplier).id
    purchase_id, lines = purchase.id, receipt_lines(purchase)

    with pytest.raises(HTTPException) as error:
        delete_purchase(session, purchase_id)
    assert error.value.status_code == 409
    assert "payment" in error.value.detail.lower()
    session.expire_all()
    assert receipt_lines(session.get(Purchase, purchase_id)) == lines
    assert session.get(PurchasePayment, payment_id).purchase_id == purchase_id
    assert stock_qty(session, product.id, a) == 10


def make_payment_type(session):
    payment_type = PaymentType(name="Bank")
    session.add(payment_type)
    session.commit()
    session.refresh(payment_type)
    return payment_type


def test_purchase_increases_warehouse_stock(session, seed):
    user, supplier = make_user(session), make_supplier(session)
    product = make_stocked_product(session, seed, qty=0)

    make_purchase(session, seed, user, supplier, product, qty=5)

    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 5


def test_purchase_payment_updates_paid_due_status(session, seed):
    user, supplier = make_user(session), make_supplier(session)
    product = make_stocked_product(session, seed, qty=0)
    purchase = make_purchase(session, seed, user, supplier, product, qty=5)
    payment_type = make_payment_type(session)

    create_purchase_payment(session, PurchasePaymentCreate(
        payment_no="PP-1", purchase_id=purchase.id, supplier_id=supplier.id,
        payment_type_id=payment_type.id, currency_id=seed["currency"].id,
        amount=40.0, payment_date=datetime.now(timezone.utc),
    ))

    session.refresh(purchase)
    assert purchase.paid_amount == Decimal("40.00")
    assert purchase.due_amount == Decimal("60.00")
    assert purchase.payment_status == "partial"


def test_pending_purchase_payment_does_not_count(session, seed):
    user, supplier = make_user(session), make_supplier(session)
    product = make_stocked_product(session, seed, qty=0)
    purchase = make_purchase(session, seed, user, supplier, product, qty=5)
    payment_type = make_payment_type(session)

    create_purchase_payment(session, PurchasePaymentCreate(
        payment_no="PP-2", purchase_id=purchase.id, supplier_id=supplier.id,
        payment_type_id=payment_type.id, currency_id=seed["currency"].id,
        amount=40.0, payment_date=datetime.now(timezone.utc), status="pending",
    ))

    session.refresh(purchase)
    assert purchase.paid_amount == Decimal("0.00")
    assert purchase.due_amount == Decimal("100.00")
    assert purchase.payment_status == "unpaid"


from app.crud.product_transfer.product_transfer import create_product_transfer
from app.crud.stock.stock_adjustment import (
    create_stock_adjustment, delete_stock_adjustment, update_stock_adjustment,
)
from app.models.stock_adjustment import StockAdjustment
from app.schemas.product_transfer.product_transfer import ProductTransferCreate
from app.schemas.product_transfer.product_transfer_item import ProductTransferItemInput
from app.schemas.stock.stock_adjustment import StockAdjustmentCreate, StockAdjustmentUpdate


def test_transfer_moves_stock_between_warehouses(session, seed):
    product = make_stocked_product(session, seed, qty=10)

    create_product_transfer(session, ProductTransferCreate(
        from_warehouse_id=seed["warehouse_a"].id,
        to_warehouse_id=seed["warehouse_b"].id,
        transfer_date=datetime.now(timezone.utc),
        product_transfer_items=[
            ProductTransferItemInput(product_id=product.id, qty=4)
        ],
    ))

    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 6
    assert stock_qty(session, product.id, seed["warehouse_b"].id) == 4


def test_increase_adjustment_adds_stock(session, seed):
    user = make_user(session)
    product = make_stocked_product(session, seed, qty=10)

    adjustment = create_stock_adjustment(session, StockAdjustmentCreate(
        user_id=user.id, product_id=product.id,
        warehouse_id=seed["warehouse_a"].id,
        adjustment_type="increase", qty=5, reason="stocktake", reference_no="",
    ))

    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 15
    assert adjustment.new_qty == 15
    assert adjustment.reference_no == "SDJ001"


def test_decrease_below_stock_is_rejected(session, seed):
    user = make_user(session)
    product = make_stocked_product(session, seed, qty=3)

    with pytest.raises(HTTPException) as error:
        create_stock_adjustment(session, StockAdjustmentCreate(
            user_id=user.id, product_id=product.id,
            warehouse_id=seed["warehouse_a"].id,
            adjustment_type="decrease", qty=5, reason="lost", reference_no="",
        ))

    assert error.value.status_code == 400
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 3


def test_adjustment_requires_effective_reason(session, seed):
    user = make_user(session)
    product = make_stocked_product(session, seed, 5)
    a = seed["warehouse_a"].id
    payload = dict(user_id=user.id, product_id=product.id, warehouse_id=a,
                   adjustment_type="decrease", qty=2, reference_no="")
    for reason in ("", "  \t "):
        with pytest.raises(ValidationError):
            StockAdjustmentCreate(**payload, reason=reason)
        with pytest.raises(ValidationError):
            StockAdjustmentUpdate(reason=reason)
    for qty in (0, -1, 1.5):
        with pytest.raises(ValidationError):
            StockAdjustmentCreate(**dict(payload, qty=qty), reason="Damaged")
        with pytest.raises(ValidationError):
            StockAdjustmentUpdate(qty=qty)

    adjustment = create_stock_adjustment(session, StockAdjustmentCreate(**payload, reason="  Damaged  "))
    adjustment_id = adjustment.id
    assert (adjustment.reason, adjustment.previous_qty, adjustment.qty, adjustment.new_qty) == ("Damaged", 5, 2, 3)
    saved = update_stock_adjustment(session, adjustment_id, StockAdjustmentUpdate(reference_no="REF"))
    assert (saved.reason, saved.reference_no, stock_qty(session, product.id, a)) == ("Damaged", "REF", 3)

    saved.reason = ""
    session.commit()
    with pytest.raises(HTTPException) as error:
        update_stock_adjustment(session, adjustment_id, StockAdjustmentUpdate(qty=1))
    assert error.value.status_code == 400
    session.expire_all()
    assert session.get(StockAdjustment, adjustment_id).reason == ""
    assert stock_qty(session, product.id, a) == 3
    repaired = update_stock_adjustment(session, adjustment_id, StockAdjustmentUpdate(reason="  Damage  "))
    assert repaired.reason == "Damage"
    assert stock_qty(session, product.id, a) == 3


@pytest.mark.parametrize("sold", [1, 8])
def test_adjustment_reason_edit_preserves_recorded_balances(session, seed, sold):
    user = make_user(session)
    product = make_stocked_product(session, seed, 5)
    warehouse_id = seed["warehouse_a"].id
    adjustment = create_stock_adjustment(session, StockAdjustmentCreate(
        user_id=user.id, product_id=product.id, warehouse_id=warehouse_id,
        adjustment_type="increase", qty=5, reason="Found stock", reference_no="",
    ))
    adjustment.reason = ""
    session.commit()
    adjustment_id = adjustment.id
    create_sale(session, sale_payload(user.id, make_customer(session).id, product.id, sold, warehouse_id))

    updated = update_stock_adjustment(session, adjustment_id, StockAdjustmentUpdate(reason="Stocktake"))
    assert (updated.reason, updated.previous_qty, updated.qty, updated.new_qty) == ("Stocktake", 5, 5, 10)
    assert stock_qty(session, product.id, warehouse_id) == 10 - sold


def test_adjustment_rejects_ambiguous_balance_rows(session, seed):
    user = make_user(session)
    product = make_stocked_product(session, seed, 2)
    a = seed["warehouse_a"].id
    payload = StockAdjustmentCreate(
        user_id=user.id, product_id=product.id, warehouse_id=a,
        adjustment_type="increase", qty=1, reason="Stocktake", reference_no="",
    )
    adjustment_id = create_stock_adjustment(session, payload).id
    session.add(WarehouseStock(product_id=product.id, warehouse_id=a, qty=6))
    session.commit()

    for request in (
        lambda: get_stock_by_product_and_warehouse(session, a, product.id),
        lambda: create_stock_adjustment(session, payload),
        lambda: update_stock_adjustment(session, adjustment_id, StockAdjustmentUpdate(qty=2)),
        lambda: delete_stock_adjustment(session, adjustment_id),
    ):
        with pytest.raises(HTTPException, match="Multiple stock rows") as error:
            request()
        assert error.value.status_code == 409
        assert [row.qty for row in session.exec(select(WarehouseStock).order_by(WarehouseStock.id))] == [3, 6]
        assert [row.id for row in session.exec(select(StockAdjustment))] == [adjustment_id]


@pytest.mark.parametrize("change", ["warehouse", "product"])
def test_adjustment_edit_cannot_relocate_stock(session, seed, change):
    user = make_user(session)
    product = make_stocked_product(session, seed, 5)
    second = make_stocked_product(session, seed, 6, name="Tea", barcode="456")
    a, b = seed["warehouse_a"].id, seed["warehouse_b"].id
    session.add(WarehouseStock(product_id=product.id, warehouse_id=b, qty=4))
    session.commit()
    adjustment = create_stock_adjustment(session, StockAdjustmentCreate(
        user_id=user.id, product_id=product.id, warehouse_id=a,
        adjustment_type="decrease", qty=2, reason="Damaged", reference_no="",
    ))
    adjustment_id = adjustment.id
    with pytest.raises(HTTPException) as error:
        update_stock_adjustment(session, adjustment_id, StockAdjustmentUpdate(**{
            f"{change}_id": b if change == "warehouse" else second.id,
        }, reason="Changed"))
    assert error.value.status_code == 409
    session.expire_all()
    saved = session.get(StockAdjustment, adjustment_id)
    assert (saved.qty, saved.product_id, saved.warehouse_id, saved.reason) == (2, product.id, a, "Damaged")
    assert stock_qty(session, product.id, a) == 3
    assert stock_qty(session, product.id, b) == 4
    assert stock_qty(session, second.id, a) == 6


from pydantic import ValidationError


def test_fractional_purchase_quantity_is_rejected(session, seed):
    user, supplier = make_user(session), make_supplier(session)
    product = make_stocked_product(session, seed, qty=0)

    with pytest.raises(ValidationError):
        make_purchase(session, seed, user, supplier, product, qty=Decimal("2.5"))

    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 0
@pytest.fixture
def allocation(session, seed):
    product = make_stocked_product(session, seed, qty=1)
    a, b = seed["warehouse_a"].id, seed["warehouse_b"].id
    for qty in [2, 2]:
        session.add(WarehouseStock(product_id=product.id, warehouse_id=b, qty=qty))
    session.commit()
    payload = sale_payload(make_user(session).id, make_customer(session).id, product.id, 3, b)
    return payload, product.id, a, b


def balances(session, product_id, *warehouses):
    return tuple(sum(session.exec(select(WarehouseStock.qty).where(
        WarehouseStock.product_id == product_id, WarehouseStock.warehouse_id == warehouse
    )).all()) for warehouse in warehouses)


def test_sale_reverses_into_recorded_warehouse(session, allocation):
    payload, product, a, b = allocation
    sale = create_sale(session, payload)
    line, = sale.sale_items
    assert (line.warehouse_id, line.qty) == (b, 3)
    assert balances(session, product, a, b) == (1, 1)
    delete_sale(session, sale.id)
    assert balances(session, product, a, b) == (1, 4)


def test_replace_warehouse(session, allocation):
    payload, product, a, b = allocation
    sale = create_sale(session, payload)
    edited = update_sale(session, sale.id, SaleUpdate(sale_items=[
        SaleItemCreate(product_id=product, qty=1, warehouse_id=a)]))
    assert edited.sale_items[0].warehouse_id == a
    assert balances(session, product, a, b) == (0, 4)


@pytest.mark.parametrize("source,qty", [(None, 3), (999, 1), ("b", 2)])
def test_failed_second_line_rolls_back(session, allocation, source, qty):
    payload, product, a, b = allocation
    payload.sale_items.append(SaleItemCreate(product_id=product,
        warehouse_id=b if source == "b" else source, qty=qty))
    with pytest.raises(HTTPException) as error:
        create_sale(session, payload)
    assert error.value.status_code == 400
    assert session.exec(select(Sale)).all() == []
    assert balances(session, product, a, b) == (1, 4)


@pytest.mark.parametrize("missing", ["warehouse", "balance"])
def test_unresolvable_reversal_preserves_invoice(session, allocation, missing):
    payload, product, a, b = allocation
    sale = create_sale(session, payload)
    line = sale.sale_items[0]
    if missing == "warehouse":
        line.warehouse_id = None
    else:
        for row in session.exec(select(WarehouseStock).where(WarehouseStock.warehouse_id == b)).all():
            session.delete(row)
    payment = SalePayment(sale_id=sale.id, user_id=payload.user_id, amount=1,
                          payment_method="Cash", reference_no="", note="")
    session.add(payment)
    session.commit()
    before = balances(session, product, a, b)
    assert update_sale(session, sale.id, SaleUpdate(status="review")).status == "review"
    for operation in [lambda: update_sale(session, sale.id, SaleUpdate(sale_items=[])),
                      lambda: delete_sale(session, sale.id)]:
        with pytest.raises(HTTPException) as error:
            operation()
        assert error.value.status_code == 409
        assert sale.sale_items == [line]
        assert sale.sale_payments == [payment]
        assert balances(session, product, a, b) == before
