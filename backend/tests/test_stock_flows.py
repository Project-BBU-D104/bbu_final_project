from datetime import datetime, timezone
from decimal import Decimal

import pytest
from fastapi import HTTPException
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlmodel import select
from sqlalchemy import event

from app.crud.product.product import create_product
from app.crud.sale.sale import create_sale, create_sale_checkout
from app.models.customer import Customer
from app.models.sale import Sale
from app.models.role import Role
from app.models.user import User
from app.models.warehouse_stock import WarehouseStock
from app.schemas.product.product import ProductCreate
from app.schemas.sale.sale import SaleCheckoutCreate, SaleCreate
from app.models.sale_payment import SalePayment
from app.schemas.sale.sale_item import SaleItemCreate
from pydantic import ValidationError


def make_user(session, seed=None):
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
    if seed is not None:
        from app.models.system_configuration import SystemConfiguration

        config = SystemConfiguration(
            company_name="Test shop",
            default_currency_id=seed["currency"].id,
            default_warehouse_id=seed["warehouse_a"].id,
        )
        session.add(config)
        session.flush()
        user.system_configuration_id = config.id
        session.add(user)
        session.commit()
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
        sale_items=[SaleItemCreate(product_id=product_id, qty=qty)],
    )


def test_sale_deducts_warehouse_stock(session, seed):
    user, customer = make_user(session, seed), make_customer(session)
    product = make_stocked_product(session, seed, qty=10)

    sale = create_sale(session, sale_payload(user.id, customer.id, product.id, 3))

    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 7
    assert sale.subtotal == Decimal("6.00")          # 3 x sale_price 2.00
    assert sale.total_amount == Decimal("6.00")
    assert sale.payment_status == "unpaid"
    assert sale.invoice_no.startswith("SALE-")


def test_checkout_saves_sale_payment_and_stock_together(session, seed):
    user, customer = make_user(session, seed), make_customer(session)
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
    from app.security import get_current_user
    from database import get_session

    user, customer = make_user(session, seed), make_customer(session)
    product = make_stocked_product(session, seed, qty=10)
    app = FastAPI()
    app.include_router(sale_routes.router)
    app.dependency_overrides[get_session] = lambda: session
    app.dependency_overrides[get_current_user] = lambda: user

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
    user, customer = make_user(session, seed), make_customer(session)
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
    user, customer = make_user(session, seed), make_customer(session)
    product = make_stocked_product(session, seed, qty=10)

    with pytest.raises(HTTPException) as error:
        create_sale(session, sale_payload(user.id, customer.id, product.id, 11))

    assert error.value.status_code == 400
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 10
    assert session.exec(select(Sale)).all() == []


def test_selling_product_with_no_stock_row_is_rejected(session, seed):
    user, customer = make_user(session, seed), make_customer(session)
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
from app.models.system_configuration import SystemConfiguration
from app.models.currency import Currency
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


def make_purchase(session, seed, user, supplier, product, qty, total="100.00", items=None):
    if user.system_configuration_id is None:
        configuration = SystemConfiguration(
            company_name="Test shop",
            default_currency_id=seed["currency"].id,
            default_warehouse_id=seed["warehouse_a"].id,
        )
        session.add(configuration)
        session.flush()
        user.system_configuration_id = configuration.id
        session.add(user)
        session.commit()
    return create_purchase(session, PurchaseCreate(
        user_id=user.id, supplier_id=supplier.id,
        warehouse_id=seed["warehouse_a"].id,
        purchase_date=datetime.now(timezone.utc),
        subtotal=Decimal(total), tax_amount=Decimal("0.00"),
        discount_amount=Decimal("0.00"), total_amount=Decimal(total),
        paid_amount=Decimal("0.00"), due_amount=Decimal(total),
        items=[receipt_line(product, qty)] if items is None else items,
    ))


def test_purchase_records_configured_currency_and_keeps_snapshot(session, seed):
    from app.crud.purchase.purchase import update_purchase
    from app.schemas.purchase.purchase import PurchaseUpdate

    user, supplier = make_user(session), make_supplier(session)
    product = make_stocked_product(session, seed, qty=0)
    purchase = make_purchase(session, seed, user, supplier, product, qty=5)
    purchase_id = purchase.id
    original_currency_id = seed["currency"].id

    other = Currency(name="Riel", code="KHR", symbol="៛", exchange_rate=4000)
    session.add(other)
    session.flush()
    config = session.get(SystemConfiguration, user.system_configuration_id)
    config.default_currency_id = other.id
    seed["currency"].symbol = "US$"
    session.add_all([config, seed["currency"]])
    session.commit()
    updated = update_purchase(session, purchase_id, PurchaseUpdate())

    assert updated.currency_id == original_currency_id
    assert updated.currency_code == "USD"
    assert updated.currency_symbol == "$"


def test_purchase_without_configured_currency_is_rejected(session, seed):
    user, supplier = make_user(session), make_supplier(session)
    product = make_stocked_product(session, seed, qty=0)
    payload = PurchaseCreate(
        user_id=user.id, supplier_id=supplier.id,
        warehouse_id=seed["warehouse_a"].id, purchase_date=datetime.now(timezone.utc),
        subtotal=1, tax_amount=0, discount_amount=0, total_amount=1,
        paid_amount=0, due_amount=1,
        items=[PurchaseItemCreate(product_id=product.id, cost_price=1, qty=1, subtotal=1)],
    )

    with pytest.raises(HTTPException, match="purchase currency"):
        create_purchase(session, payload)

    assert session.exec(select(Purchase)).all() == []
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 0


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


def test_purchase_checks_converted_product_cost_before_saving(session, seed):
    user, supplier = make_user(session), make_supplier(session)
    product = make_stocked_product(session, seed, qty=0)
    usd = seed["currency"]
    config = SystemConfiguration(company_name="Shop", default_currency_id=usd.id)
    riel = Currency(name="Riel", code="KHR", symbol="៛", exchange_rate=4100)
    session.add_all([config, riel])
    session.flush()
    user.system_configuration_id = config.id
    product.currency_id = riel.id
    session.add_all([user, product])
    session.commit()
    purchase = PurchaseCreate(
        user_id=user.id, supplier_id=supplier.id, warehouse_id=seed["warehouse_a"].id,
        expected_currency_id=usd.id, purchase_date=datetime.now(timezone.utc),
        subtotal=Decimal("3.90"), total_amount=Decimal("3.90"), due_amount=Decimal("3.90"),
        tax_amount=0, discount_amount=0, paid_amount=0,
        items=[PurchaseItemCreate(product_id=product.id, qty=20, cost_price=800, subtotal=16000)],
    )
    with pytest.raises(HTTPException) as error:
        create_purchase(session, purchase)
    assert error.value.status_code == 409
    purchase.items[0].subtotal = Decimal("3.90")
    saved = create_purchase(session, purchase)
    assert saved.currency_id == usd.id
    assert saved.subtotal == saved.purchase_items[0].subtotal == Decimal("3.90")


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


@pytest.mark.parametrize("rate,credit,due,status", [
    (4000, "10.00", "0.00", "paid"),
    (4100, "9.76", "0.24", "partial"),
])
def test_riel_payment_credits_dollar_purchase(session, seed, rate, credit, due, status):
    user, supplier = make_user(session), make_supplier(session)
    product = make_stocked_product(session, seed, qty=0)
    purchase = make_purchase(session, seed, user, supplier, product, qty=1, total="10.00")
    riel = Currency(name="Riel", code="KHR", symbol="៛", exchange_rate=rate)
    session.add(riel)
    session.flush()
    payment = create_purchase_payment(session, PurchasePaymentCreate(
        payment_no="", purchase_id=purchase.id, supplier_id=supplier.id,
        payment_type_id=make_payment_type(session).id, currency_id=riel.id,
        amount=40000, payment_date=datetime.now(timezone.utc),
    ))
    assert payment.amount == 40000
    assert payment.purchase_currency_amount == Decimal(credit)
    session.refresh(purchase)
    assert purchase.due_amount == Decimal(due)
    assert purchase.payment_status == status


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
        adjustment_type="increase", source_type="count_correction", qty=5,
        reason="stocktake", reference_no="",
    ))

    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 15
    assert adjustment.new_qty == 15
    assert adjustment.reference_no == "SDJ001"
    assert adjustment.source_type == "count_correction"


def test_increase_adjustment_requires_correction_source(session, seed):
    user = make_user(session)
    product = make_stocked_product(session, seed, qty=10)
    a = seed["warehouse_a"].id
    for source in ("damage", "expiry", "loss", "other"):
        with pytest.raises(HTTPException) as error:
            create_stock_adjustment(session, StockAdjustmentCreate(
                user_id=user.id, product_id=product.id, warehouse_id=a,
                adjustment_type="increase", source_type=source, qty=2,
                reason="Received", reference_no="REF",
            ))
        assert error.value.status_code == 400
    with pytest.raises(HTTPException) as error:
        create_stock_adjustment(session, StockAdjustmentCreate(
            user_id=user.id, product_id=product.id, warehouse_id=a,
            adjustment_type="increase", source_type="found", qty=2,
            reason="Found stock", reference_no="  ",
        ))
    assert error.value.status_code == 400
    assert stock_qty(session, product.id, a) == 10

    adjustment = create_stock_adjustment(session, StockAdjustmentCreate(
        user_id=user.id, product_id=product.id, warehouse_id=a,
        adjustment_type="increase", source_type="found", qty=2,
        reason="Found stock", reference_no="FOUND-1",
    ))
    assert stock_qty(session, product.id, a) == 12
    with pytest.raises(HTTPException) as error:
        update_stock_adjustment(session, adjustment.id, StockAdjustmentUpdate(source_type="damage"))
    assert error.value.status_code == 400
    assert stock_qty(session, product.id, a) == 12


def test_decrease_below_stock_is_rejected(session, seed):
    user = make_user(session)
    product = make_stocked_product(session, seed, qty=3)

    with pytest.raises(HTTPException) as error:
        create_stock_adjustment(session, StockAdjustmentCreate(
            user_id=user.id, product_id=product.id,
            warehouse_id=seed["warehouse_a"].id,
            adjustment_type="decrease", source_type="loss", qty=5,
            reason="lost", reference_no="",
        ))

    assert error.value.status_code == 400
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 3


def test_adjustment_requires_effective_reason(session, seed):
    user = make_user(session)
    product = make_stocked_product(session, seed, 5)
    a = seed["warehouse_a"].id
    payload = dict(user_id=user.id, product_id=product.id, warehouse_id=a,
                   adjustment_type="decrease", source_type="loss", qty=2,
                   reference_no="")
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
    user = make_user(session, seed)
    product = make_stocked_product(session, seed, 5)
    warehouse_id = seed["warehouse_a"].id
    adjustment = create_stock_adjustment(session, StockAdjustmentCreate(
        user_id=user.id, product_id=product.id, warehouse_id=warehouse_id,
        adjustment_type="increase", source_type="count_correction", qty=5,
        reason="Found stock", reference_no="",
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
        adjustment_type="increase", source_type="count_correction", qty=1,
        reason="Stocktake", reference_no="",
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
        adjustment_type="decrease", source_type="damage", qty=2,
        reason="Damaged", reference_no="",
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
