from datetime import datetime, timedelta, timezone
from decimal import Decimal

from app.models.category import Category
from app.models.currency import Currency
from app.models.customer import Customer
from app.models.product import Product
from app.models.role import Role
from app.models.sale import Sale
from app.models.sale_items import SaleItems
from app.models.system_configuration import SystemConfiguration
from app.models.user import User
from app.models.warehouse_stock import WarehouseStock
from app.routes.dashboard import dashboard


def _add_sale(session, user, customer, invoice_no, sale_date, currency_code, total, lines):
    sale = Sale(
        user_id=user.id,
        customer_id=customer.id,
        invoice_no=invoice_no,
        sale_date=sale_date,
        subtotal=Decimal(total),
        tax_amount=Decimal("0.00"),
        discount_amount=Decimal("0.00"),
        total_amount=Decimal(total),
        paid_amount=Decimal(total),
        due_amount=Decimal("0.00"),
        payment_status="paid",
        status="Completed",
        payment_method="Cash",
        currency_code=currency_code,
    )
    session.add(sale)
    session.flush()
    for product, qty, subtotal in lines:
        session.add(SaleItems(
            sale_id=sale.id,
            product_id=product.id,
            qty=qty,
            sale_price=Decimal(subtotal) / qty,
            subtotal=Decimal(subtotal),
        ))
    return sale


def test_dashboard_converts_amounts_to_default_currency(session, seed):
    riel = Currency(name="Riel", code="KHR", symbol="៛", exchange_rate=4000.0)
    role = Role(name="Cashier")
    session.add_all([riel, role])
    session.flush()
    session.refresh(riel)
    config = SystemConfiguration(
        company_name="Test shop",
        default_currency_id=riel.id,
        default_warehouse_id=seed["warehouse_a"].id,
        low_stock_warning=5,
    )
    session.add(config)
    session.flush()
    user = User(
        name="Cashier",
        email="cashier@example.com",
        password="x",
        role_id=role.id,
        system_configuration_id=config.id,
        phone=None,
        photo=None,
        is_active=True,
    )
    customer = Customer(name="Walk-in")
    snacks = Category(name="Snacks")
    session.add_all([user, customer, snacks])
    session.flush()

    riel_product = Product(
        category_id=seed["category"].id,
        currency_id=riel.id,
        unit_id=seed["unit"].id,
        name="Riel item",
        barcode="KHR-1",
        photo="",
        cost_price=Decimal("4000.00"),
        sale_price=Decimal("6000.00"),
    )
    usd_product = Product(
        category_id=snacks.id,
        currency_id=seed["currency"].id,
        unit_id=seed["unit"].id,
        name="Dollar item",
        barcode="USD-1",
        photo="",
        cost_price=Decimal("2.00"),
        sale_price=Decimal("3.00"),
    )
    session.add_all([riel_product, usd_product])
    session.flush()
    session.add_all([
        WarehouseStock(product_id=riel_product.id, warehouse_id=seed["warehouse_a"].id, qty=10),
        WarehouseStock(product_id=usd_product.id, warehouse_id=seed["warehouse_a"].id, qty=5),
    ])

    now = datetime.now(timezone.utc)
    previous_month = (
        now.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
        - timedelta(days=1)
    )
    _add_sale(session, user, customer, "KHR-1", now, "KHR", "6000.00", [
        (riel_product, 1, "6000.00"),
    ])
    _add_sale(session, user, customer, "USD-1", now, "USD", "10.00", [
        (usd_product, 2, "10.00"),
    ])
    _add_sale(session, user, customer, "OLD-1", previous_month, "USD", "5.00", [
        (usd_product, 1, "5.00"),
    ])
    pending = _add_sale(session, user, customer, "PENDING-1", now, "USD", "20.00", [
        (riel_product, 9, "20.00"),
    ])
    pending.status = "pending"
    session.commit()

    kpi = dashboard.get_kpi_data(session=session, user=user)
    assert Decimal(str(kpi["total_stock_value"])) == Decimal("80000")
    assert kpi["low_stock_alerts"] == 1
    assert Decimal(str(kpi["stock_movement"])) == Decimal("3")
    assert kpi["currency_code"] == "KHR"
    assert kpi["currency_symbol"] == "៛"

    monthly = dashboard.get_monthly_sales(session=session, user=user)
    assert len(monthly) == 2
    assert [Decimal(str(row["amount"])) for row in monthly] == [
        Decimal("20000"),
        Decimal("46000"),
    ]

    categories = dashboard.get_revenue_by_category(session=session, user=user)
    assert {row["category"]: Decimal(str(row["amount"])) for row in categories} == {
        "Snacks": Decimal("60000"),
        "Drinks": Decimal("6000"),
    }

    low_stock = dashboard.get_low_stock_products(session=session, user=user)
    assert len(low_stock) == 1
    assert low_stock[0]["product_name"] == "Dollar item"
    assert Decimal(str(low_stock[0]["price"])) == Decimal("12000")
    assert Decimal(str(low_stock[0]["stock_quantity"])) == Decimal("5")

    top = dashboard.get_top_selling_products(session=session, user=user)
    assert [(row["product_name"], Decimal(str(row["total_sold"])), Decimal(str(row["total_revenue"]))) for row in top] == [
        ("Dollar item", Decimal("3"), Decimal("60000")),
        ("Riel item", Decimal("1"), Decimal("6000")),
    ]
