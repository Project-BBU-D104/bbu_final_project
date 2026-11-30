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


def sale_payload(user_id, customer_id, product_id, qty):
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


from app.crud.purchase.purchase import create_purchase
from app.crud.purchase.purchase_payment import create_purchase_payment
from app.models.payment_type import PaymentType
from app.models.supplier import Supplier
from app.models.system_configuration import SystemConfiguration
from app.models.currency import Currency
from app.models.purchase import Purchase
from app.schemas.purchase.purchase import PurchaseCreate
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


def make_purchase(session, seed, user, supplier, product, qty, total="100.00"):
    if user.system_configuration_id is None:
        configuration = SystemConfiguration(
            company_name="Test shop", default_currency_id=seed["currency"].id,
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
        items=[PurchaseItemCreate(
            product_id=product.id, cost_price=Decimal("1.00"),
            qty=Decimal(qty), subtotal=Decimal(qty),
        )],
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
from app.crud.stock.stock_adjustment import create_stock_adjustment
from app.schemas.product_transfer.product_transfer import ProductTransferCreate
from app.schemas.product_transfer.product_transfer_item import ProductTransferItemInput
from app.schemas.stock.stock_adjustment import StockAdjustmentCreate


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


from pydantic import ValidationError


def test_fractional_purchase_quantity_is_rejected(session, seed):
    user, supplier = make_user(session), make_supplier(session)
    product = make_stocked_product(session, seed, qty=0)

    with pytest.raises(ValidationError):
        make_purchase(session, seed, user, supplier, product, qty=Decimal("2.5"))

    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 0
