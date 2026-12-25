import importlib.util
from datetime import datetime, timezone
from decimal import Decimal
from pathlib import Path

import pytest
import sqlalchemy as sa
from alembic.migration import MigrationContext
from alembic.operations import Operations
from fastapi import HTTPException
from sqlalchemy.pool import StaticPool
from sqlmodel import Session, SQLModel, create_engine, select

import app.models  # noqa: F401  (registers every table on SQLModel.metadata)
from app.crud.customer.customer import (
    create_customer,
    delete_customer,
    ensure_walk_in_customer,
    get_all_customer,
    get_customer,
    update_customer,
)
from app.crud.sale.sale import create_sale, create_sale_checkout, get_sale, update_sale
from app.crud.sale.sale_payment import (
    create_sale_payment,
    delete_sale_payment,
    update_sale_payment,
)
from app.models.customer import Customer
from app.models.sale import Sale
from app.models.sale_items import SaleItems
from app.models.sale_payment import SalePayment
from app.schemas.customer.customer import CustomerCreate, CustomerUpdate
from app.schemas.sale.sale import SaleCheckoutCreate, SaleCreate, SaleRead, SaleUpdate
from app.schemas.sale.sale_item import SaleItemCreate
from app.schemas.sale.sale_payment import SalePaymentCreate, SalePaymentUpdate
from app.seeders import create_default_data
from test_stock_flows import (
    make_stocked_product,
    make_user,
    sale_payload,
    stock_qty,
)


def walk_in_sale_payload(user_id, product_id, qty, paid=None):
    payload = sale_payload(user_id, None, product_id, qty)
    if paid is not None:
        payload = payload.model_copy(update={"paid_amount": Decimal(paid)})
    return payload


def make_reseller(session):
    return create_customer(
        session,
        CustomerCreate(
            name="Reseller",
            photo="",
            phone="012345678",
            address="Market",
            is_active=True,
        ),
    )


def checkout_payload(sale, reference_no="PAY-1"):
    return SaleCheckoutCreate(**sale.model_dump(), reference_no=reference_no)


def test_missing_customer_resolves_the_same_walk_in_row(session, seed):
    user = make_user(session, seed)
    product = make_stocked_product(session, seed, 10)

    direct = create_sale(
        session, walk_in_sale_payload(user.id, product.id, 1, paid="2.00")
    )
    result = create_sale_checkout(
        session, checkout_payload(walk_in_sale_payload(user.id, product.id, 1))
    )

    second = get_sale(session, result["id"])
    direct_read = SaleRead.model_validate(get_sale(session, direct.id)).model_dump(mode="json")

    assert direct.customer_id == second.customer_id
    assert direct_read["customer"]["is_walk_in"] is True
    walk_in_rows = session.exec(select(Customer).where(Customer.is_walk_in == True)).all()
    assert len(walk_in_rows) == 1
    assert walk_in_rows[0].name == "Walk-in Customer"
    assert session.exec(select(Sale)).all()


def test_walk_in_sale_with_due_is_rejected_and_changes_nothing(session, seed):
    user = make_user(session, seed)
    product = make_stocked_product(session, seed, 10)

    with pytest.raises(HTTPException, match="Walk-in sales must be fully paid.") as error:
        create_sale(session, walk_in_sale_payload(user.id, product.id, 3, paid="2.00"))

    assert error.value.status_code == 400
    assert session.exec(select(Sale)).all() == []
    assert session.exec(select(SaleItems)).all() == []
    assert session.exec(select(SalePayment)).all() == []
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 10


def test_checkout_with_missing_customer_deducts_warehouse_stock(session, seed):
    user = make_user(session, seed)
    product = make_stocked_product(session, seed, 10)

    result = create_sale_checkout(
        session, checkout_payload(walk_in_sale_payload(user.id, product.id, 3))
    )

    sale = get_sale(session, result["id"])
    assert sale.customer.is_walk_in is True
    assert sale.customer_id == ensure_walk_in_customer(session).id
    assert sale.paid_amount == Decimal("6.00")
    assert sale.due_amount == Decimal("0.00")
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 7


def test_reseller_customer_is_still_used_and_can_owe_balance(session, seed):
    user = make_user(session, seed)
    reseller = make_reseller(session)
    product = make_stocked_product(session, seed, 10)

    sale = create_sale(session, sale_payload(user.id, reseller.id, product.id, 3))

    assert sale.customer_id == reseller.id
    assert sale.due_amount == Decimal("6.00")
    read = SaleRead.model_validate(get_sale(session, sale.id)).model_dump(mode="json")
    assert read["customer"]["name"] == "Reseller"
    assert read["customer"]["is_walk_in"] is False


def test_missing_explicit_customer_is_rejected_and_changes_nothing(session, seed):
    user = make_user(session, seed)
    product = make_stocked_product(session, seed, 10)

    with pytest.raises(HTTPException) as error:
        create_sale(session, sale_payload(user.id, 9999, product.id, 1))

    assert error.value.status_code == 404
    assert session.exec(select(Sale)).all() == []
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 10


def test_walk_in_customer_listing_management_and_lookup(session):
    walk_in = ensure_walk_in_customer(session)
    reseller = make_reseller(session)

    assert [customer.id for customer in get_all_customer(session)] == [reseller.id]
    assert get_customer(session, walk_in.id) is None
    assert get_customer(session, reseller.id).id == reseller.id

    with pytest.raises(HTTPException, match="The Walk-in customer is managed by the system.") as error:
        update_customer(session, walk_in.id, CustomerUpdate(name="Hacked"))
    assert error.value.status_code == 400

    with pytest.raises(HTTPException, match="The Walk-in customer is managed by the system.") as error:
        delete_customer(session, walk_in.id)
    assert error.value.status_code == 400
    assert session.get(Customer, walk_in.id) is not None


def test_ensure_walk_in_customer_is_idempotent(session):
    first = ensure_walk_in_customer(session)
    second = ensure_walk_in_customer(session)

    assert first.id == second.id
    assert first.name == "Walk-in Customer"
    assert first.phone == "" and first.address == "" and first.photo == ""
    assert first.is_active is True and first.is_walk_in is True
    assert len(session.exec(select(Customer)).all()) == 1


def test_default_data_seeder_creates_single_walk_in_customer(monkeypatch):
    engine = create_engine(
        "sqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    SQLModel.metadata.create_all(engine)
    monkeypatch.setattr(create_default_data, "engine", engine)

    create_default_data.create_default_data()
    create_default_data.create_default_data()

    with Session(engine) as session:
        walk_in_rows = session.exec(select(Customer).where(Customer.is_walk_in == True)).all()
        assert len(walk_in_rows) == 1
        assert walk_in_rows[0].name == "Walk-in Customer"


def test_updating_walk_in_sale_to_owe_is_rejected_and_restores_stock(session, seed):
    user = make_user(session, seed)
    product = make_stocked_product(session, seed, 10)
    result = create_sale_checkout(
        session, checkout_payload(walk_in_sale_payload(user.id, product.id, 1))
    )

    with pytest.raises(HTTPException, match="Walk-in sales must be fully paid.") as error:
        update_sale(
            session,
            result["id"],
            SaleUpdate(sale_items=[SaleItemCreate(product_id=product.id, qty=2)]),
        )

    assert error.value.status_code == 400
    sale = get_sale(session, result["id"])
    assert sale.subtotal == Decimal("2.00")
    assert [item.qty for item in sale.sale_items] == [1]
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 9


def test_changing_unpaid_sale_customer_to_walk_in_is_rejected(session, seed):
    user = make_user(session, seed)
    reseller = make_reseller(session)
    product = make_stocked_product(session, seed, 10)
    sale = create_sale(session, sale_payload(user.id, reseller.id, product.id, 1))
    walk_in = ensure_walk_in_customer(session)

    with pytest.raises(HTTPException, match="Walk-in sales must be fully paid."):
        update_sale(session, sale.id, SaleUpdate(customer_id=walk_in.id))

    session.refresh(sale)
    assert sale.customer_id == reseller.id


def test_payment_recalculation_creating_due_on_walk_in_rolls_back(session, seed):
    user = make_user(session, seed)
    product = make_stocked_product(session, seed, 10)
    result = create_sale_checkout(
        session, checkout_payload(walk_in_sale_payload(user.id, product.id, 3))
    )
    sale = get_sale(session, result["id"])
    payment = session.exec(
        select(SalePayment).where(SalePayment.sale_id == sale.id)
    ).one()

    with pytest.raises(HTTPException, match="Walk-in sales must be fully paid.") as error:
        update_sale_payment(session, payment.id, SalePaymentUpdate(amount=Decimal("4.00")))
    assert error.value.status_code == 400
    session.refresh(payment)
    session.refresh(sale)
    assert payment.amount == Decimal("6.00")
    assert sale.paid_amount == Decimal("6.00")
    assert sale.due_amount == Decimal("0.00")

    with pytest.raises(HTTPException, match="Walk-in sales must be fully paid."):
        delete_sale_payment(session, payment.id)
    assert session.get(SalePayment, payment.id) is not None
    session.refresh(sale)
    assert sale.due_amount == Decimal("0.00")


def test_create_payment_creating_due_on_walk_in_rolls_back(session, seed):
    user = make_user(session, seed)
    walk_in = ensure_walk_in_customer(session)
    sale = Sale(
        user_id=user.id,
        customer_id=walk_in.id,
        invoice_no="SALE-W1",
        sale_date=datetime.now(timezone.utc),
        subtotal=Decimal("10.00"),
        tax_amount=Decimal("0.00"),
        discount_amount=Decimal("0.00"),
        total_amount=Decimal("10.00"),
        paid_amount=Decimal("0.00"),
        due_amount=Decimal("10.00"),
        payment_status="unpaid",
        status="completed",
        payment_method="Cash",
    )
    session.add(sale)
    session.commit()
    session.refresh(sale)

    with pytest.raises(HTTPException, match="Walk-in sales must be fully paid."):
        create_sale_payment(
            session,
            SalePaymentCreate(
                user_id=user.id,
                sale_id=sale.id,
                amount=Decimal("4.00"),
                payment_method="Cash",
                reference_no="SP-1",
                payment_date=datetime.now(timezone.utc),
                note="",
                created_at=datetime.now(timezone.utc),
            ),
        )

    assert session.exec(select(SalePayment)).all() == []


def test_walk_in_migration_sets_false_for_existing_rows_and_downgrades():
    path = Path(__file__).parents[1] / "alembic/versions/4b8e2f1c9a7d_add_customer_is_walk_in.py"
    spec = importlib.util.spec_from_file_location("walk_in_migration", path)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    engine = sa.create_engine("sqlite://")
    with engine.begin() as connection:
        connection.execute(sa.text(
            "CREATE TABLE customers (id INTEGER PRIMARY KEY, name VARCHAR NOT NULL)"
        ))
        connection.execute(sa.text(
            "INSERT INTO customers (id, name) VALUES (1, 'Reseller'), (2, 'Old Customer')"
        ))
        with Operations.context(MigrationContext.configure(connection)):
            migration.upgrade()
            rows = connection.execute(sa.text(
                "SELECT is_walk_in FROM customers ORDER BY id"
            )).scalars().all()
            assert rows == [0, 0]
            column = next(
                column for column in sa.inspect(connection).get_columns("customers")
                if column["name"] == "is_walk_in"
            )
            assert column["nullable"] is False

            migration.downgrade()
        assert [column["name"] for column in sa.inspect(connection).get_columns("customers")] == ["id", "name"]
