import pytest
import importlib.util
from pathlib import Path
from alembic.migration import MigrationContext
from alembic.operations import Operations
from fastapi import HTTPException
from sqlalchemy import create_engine, inspect, text
from sqlmodel import select

from app.crud.sale.sale import create_sale, delete_sale, update_sale
from app.crud.sale.sale import create_converted_sale_checkout
from app.models.sale import Sale
from app.models.sale_payment import SalePayment
from app.models.system_configuration import SystemConfiguration
from app.models.warehouse_stock import WarehouseStock
from app.schemas.sale.sale import SaleUpdate
from app.schemas.sale.sale_item import SaleItemCreate
from test_sale_currency_checkout import checkout_for, configured_sale
from test_stock_flows import make_customer, make_stocked_product, make_user, sale_payload, stock_qty


def set_warehouse(session, user, warehouse_id):
    config = session.get(SystemConfiguration, user.system_configuration_id)
    config.default_warehouse_id = warehouse_id
    session.add(config)
    session.commit()


def test_sale_uses_configured_warehouse_and_restores_it_after_config_change(session, seed):
    user, customer = make_user(session, seed), make_customer(session)
    product = make_stocked_product(session, seed, 10)
    session.add(WarehouseStock(product_id=product.id, warehouse_id=seed["warehouse_b"].id, qty=8))
    session.commit()
    set_warehouse(session, user, seed["warehouse_b"].id)

    sale = create_sale(session, sale_payload(user.id, customer.id, product.id, 3))
    assert sale.warehouse_id == seed["warehouse_b"].id
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 10
    assert stock_qty(session, product.id, seed["warehouse_b"].id) == 5

    set_warehouse(session, user, seed["warehouse_a"].id)
    update_sale(session, sale.id, SaleUpdate(sale_items=[SaleItemCreate(product_id=product.id, qty=2)]))
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 10
    assert stock_qty(session, product.id, seed["warehouse_b"].id) == 6
    delete_sale(session, sale.id)
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 10
    assert stock_qty(session, product.id, seed["warehouse_b"].id) == 8


def test_sale_cannot_use_stock_from_another_warehouse(session, seed):
    user, customer = make_user(session, seed), make_customer(session)
    product = make_stocked_product(session, seed, 10)
    session.add(WarehouseStock(product_id=product.id, warehouse_id=seed["warehouse_b"].id, qty=1))
    session.commit()
    set_warehouse(session, user, seed["warehouse_b"].id)
    with pytest.raises(HTTPException, match="Not enough stock"):
        create_sale(session, sale_payload(user.id, customer.id, product.id, 2))
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 10
    assert stock_qty(session, product.id, seed["warehouse_b"].id) == 1
    assert session.exec(select(Sale)).all() == []


def test_sale_requires_default_warehouse(session, seed):
    user, customer = make_user(session), make_customer(session)
    product = make_stocked_product(session, seed, 10)
    with pytest.raises(HTTPException, match="no sale warehouse"):
        create_sale(session, sale_payload(user.id, customer.id, product.id, 1))
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 10
    assert session.exec(select(Sale)).all() == []


def test_checkout_rejects_changed_warehouse_without_saving(session, seed):
    user, customer, _, _, target = configured_sale(session, seed)
    product = make_stocked_product(session, seed, 10)
    checkout = checkout_for(user, customer, [(product, 1)], target, "8000")
    set_warehouse(session, user, seed["warehouse_b"].id)
    with pytest.raises(HTTPException) as error:
        create_converted_sale_checkout(session, checkout)
    assert error.value.status_code == 409
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 10
    assert session.exec(select(Sale)).all() == []
    assert session.exec(select(SalePayment)).all() == []


def test_legacy_sale_with_ambiguous_stock_is_not_restored_to_a_guess(session, seed):
    user, customer = make_user(session, seed), make_customer(session)
    product = make_stocked_product(session, seed, 10)
    sale = create_sale(session, sale_payload(user.id, customer.id, product.id, 1))
    sale.warehouse_id = None
    session.add(sale)
    session.add(WarehouseStock(product_id=product.id, warehouse_id=seed["warehouse_b"].id, qty=8))
    session.commit()
    with pytest.raises(HTTPException, match="without a recorded warehouse"):
        delete_sale(session, sale.id)
    assert stock_qty(session, product.id, seed["warehouse_a"].id) == 9
    assert stock_qty(session, product.id, seed["warehouse_b"].id) == 8


def test_warehouse_migration_preserves_legacy_sales():
    path = Path(__file__).resolve().parents[1] / "alembic/versions/f2a41b6d98c0_sale_warehouse.py"
    spec = importlib.util.spec_from_file_location("sale_warehouse_migration", path)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    engine = create_engine("sqlite://")
    with engine.begin() as connection:
        connection.execute(text("CREATE TABLE warehouses (id INTEGER PRIMARY KEY)"))
        connection.execute(text("CREATE TABLE sales (id INTEGER PRIMARY KEY)"))
        connection.execute(text("INSERT INTO sales (id) VALUES (1)"))
        with Operations.context(MigrationContext.configure(connection)):
            migration.upgrade()
            assert connection.execute(text("SELECT warehouse_id FROM sales WHERE id = 1")).scalar_one() is None
            assert inspect(connection).get_foreign_keys("sales")[0]["referred_table"] == "warehouses"
            migration.downgrade()
        assert [column["name"] for column in inspect(connection).get_columns("sales")] == ["id"]
