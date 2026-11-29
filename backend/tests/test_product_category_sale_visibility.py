from decimal import Decimal
import pytest

from app.models.category import Category
from app.models.product import Product
from app.models.currency import Currency
from app.models.warehouse_stock import WarehouseStock
from app.routes.api import product_category
from test_stock_flows import make_user


@pytest.fixture
def sale_user(session, seed):
    return make_user(session, seed)


def make_product(seed, name, category=None):
    product = Product(
        category_id=(category or seed["category"]).id,
        unit_id=seed["unit"].id,
        currency_id=seed["currency"].id,
        name=name,
        barcode=name.lower().replace(" ", "-"),
        photo="",
        cost_price=Decimal("1.00"),
        sale_price=Decimal("2.00"),
    )
    return product


def stock_for(session, product, warehouse, qty):
    session.add(
        WarehouseStock(
            product_id=product.id,
            warehouse_id=warehouse.id,
            qty=qty,
        )
    )


def product_ids_by_category(response):
    return {
        category["id"]: [product["id"] for product in category["products"]]
        for category in response
    }


def test_sale_products_exclude_products_without_warehouse(session, seed, sale_user):
    assigned = make_product(seed, "Assigned Coke")
    missing = make_product(seed, "Missing Warehouse")
    session.add_all([assigned, missing])
    session.commit()
    session.refresh(assigned)
    session.refresh(missing)

    stock_for(session, assigned, seed["warehouse_a"], 5)
    stock_for(session, missing, seed["warehouse_b"], 5)
    session.commit()

    response = product_category.get_product_category(session, sale_user)

    assert product_ids_by_category(response)[seed["category"].id] == [assigned.id]


def test_sale_products_include_warehouse_with_zero_quantity(
    session, seed, sale_user
):
    zero_qty = make_product(seed, "Zero Qty Coke")
    session.add(zero_qty)
    session.commit()
    session.refresh(zero_qty)

    stock_for(session, zero_qty, seed["warehouse_a"], 0)
    session.commit()

    response = product_category.get_product_category(session, sale_user)

    assert product_ids_by_category(response)[seed["category"].id] == [zero_qty.id]


def test_sale_products_hide_categories_without_visible_products(
    session, seed, sale_user
):
    hidden_category = Category(name="Hidden Category")
    session.add(hidden_category)
    session.commit()
    session.refresh(hidden_category)

    hidden = make_product(seed, "Hidden Product", category=hidden_category)
    session.add(hidden)
    session.commit()

    response = product_category.get_product_category(session, sale_user)

    assert hidden_category.id not in product_ids_by_category(response)


def test_sale_products_expose_configured_warehouse_qty(session, seed, sale_user):
    product = make_product(seed, "Two Warehouse Qty")
    session.add(product)
    session.commit()
    session.refresh(product)

    stock_for(session, product, seed["warehouse_a"], 3)
    stock_for(session, product, seed["warehouse_b"], 4)
    session.commit()

    response = product_category.get_product_category(session, sale_user)

    [sale_product] = response[0]["products"]
    assert sale_product["qty"] == 3


def test_sale_products_include_their_own_currency(session, seed, sale_user):
    riel = Currency(name="Riel", code="KHR", symbol="៛", exchange_rate=4000)
    session.add(riel)
    session.flush()
    dollar_product = make_product(seed, "Dollar product")
    riel_product = make_product(seed, "Riel product")
    riel_product.currency_id = riel.id
    session.add_all([dollar_product, riel_product])
    session.flush()
    stock_for(session, dollar_product, seed["warehouse_a"], 2)
    stock_for(session, riel_product, seed["warehouse_a"], 3)
    session.commit()
    products = product_category.get_product_category(session, sale_user)[0]["products"]
    by_name = {product["name"]: product for product in products}
    assert by_name["Dollar product"]["currency"] == {
        "id": seed["currency"].id,
        "name": "US Dollar",
        "code": "USD",
        "symbol": "$",
    }
    assert by_name["Riel product"]["currency"] == {
        "id": riel.id,
        "name": "Riel",
        "code": "KHR",
        "symbol": "៛",
    }


def test_sale_products_are_not_duplicated_across_warehouses(
    session, seed, sale_user
):
    product = make_product(seed, "Two Warehouse Coke")
    session.add(product)
    session.commit()
    session.refresh(product)

    stock_for(session, product, seed["warehouse_a"], 3)
    stock_for(session, product, seed["warehouse_b"], 4)
    session.commit()

    response = product_category.get_product_category(session, sale_user)

    assert product_ids_by_category(response)[seed["category"].id] == [product.id]
