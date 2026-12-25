from datetime import datetime, timezone

from fastapi import APIRouter, Depends
from sqlalchemy import extract, func, select
from sqlmodel import Session
from database import get_session
from app.models.category import Category
from app.models.currency import Currency
from app.models.product import Product
from app.models.sale import Sale
from app.models.sale_items import SaleItems
from app.models.system_configuration import SystemConfiguration
from app.models.warehouse_stock import WarehouseStock
from app.security import get_current_user
from app.crud.system_configuration.system_configuration import get_low_stock_warning

router = APIRouter(
    prefix="/api",
    tags=["Dashboard"],
)


def _default_currency(session: Session, user) -> Currency | None:
    configuration = None
    if user.system_configuration_id is not None:
        configuration = session.get(SystemConfiguration, user.system_configuration_id)
    if configuration is None:
        configuration = session.execute(
            select(SystemConfiguration).order_by(SystemConfiguration.id)
        ).scalars().first()
    return (
        session.get(Currency, configuration.default_currency_id)
        if configuration else None
    )


def _default_rate(session: Session, user) -> float:
    currency = _default_currency(session, user)
    return float(currency.exchange_rate) if currency else 1.0


def _current_month_bounds() -> tuple[datetime, datetime]:
    now = datetime.now(timezone.utc)
    start = now.replace(day=1, hour=0, minute=0, second=0, microsecond=0)
    if start.month == 12:
        end = start.replace(year=start.year + 1, month=1)
    else:
        end = start.replace(month=start.month + 1)
    return start, end


def _completed_sale_filters() -> tuple:
    return (func.lower(Sale.status) == "completed", Sale.deleted_at.is_(None))


@router.get("/kpi-data")
def get_kpi_data(
    session: Session = Depends(get_session),
    user = Depends(get_current_user),
):
    threshold = int(get_low_stock_warning(session, user.system_configuration_id))
    currency = _default_currency(session, user)
    default_rate = float(currency.exchange_rate) if currency else 1.0
    month_start, month_end = _current_month_bounds()

    stock_value = (
        select(
            func.coalesce(
                func.sum(
                    WarehouseStock.qty
                    * Product.cost_price
                    * default_rate
                    / Currency.exchange_rate
                ),
                0,
            )
        )
        .select_from(WarehouseStock)
        .join(Product, Product.id == WarehouseStock.product_id)
        .join(Currency, Currency.id == Product.currency_id)
        .scalar_subquery()
    )
    low_stock = (
        select(func.count())
        .select_from(
            select(Product.id)
            .join(WarehouseStock, WarehouseStock.product_id == Product.id)
            .group_by(Product.id)
            .having(func.sum(WarehouseStock.qty) <= threshold)
            .subquery()
        )
        .scalar_subquery()
    )
    stock_movement = (
        select(func.coalesce(func.sum(SaleItems.qty), 0))
        .select_from(SaleItems)
        .join(Sale, Sale.id == SaleItems.sale_id)
        .where(
            *_completed_sale_filters(),
            Sale.sale_date >= month_start,
            Sale.sale_date < month_end,
        )
        .scalar_subquery()
    )

    row = session.execute(
        select(
            stock_value.label("total_stock_value"),
            low_stock.label("low_stock_alerts"),
            stock_movement.label("stock_movement"),
        )
    ).mappings().one()
    result = dict(row)
    result["currency_code"] = currency.code if currency else None
    result["currency_symbol"] = currency.symbol if currency else None
    return result


@router.get("/monthly-sales")
def get_monthly_sales(
    session: Session = Depends(get_session),
    user = Depends(get_current_user),
):
    default_rate = _default_rate(session, user)
    sale_year = extract("year", Sale.sale_date)
    sale_month = extract("month", Sale.sale_date)
    amount = func.sum(
        Sale.total_amount
        * default_rate
        / func.coalesce(Currency.exchange_rate, default_rate)
    )
    recent = (
        select(
            sale_year.label("sale_year"),
            sale_month.label("sale_month"),
            amount.label("amount"),
        )
        .select_from(Sale)
        .outerjoin(Currency, Currency.code == Sale.currency_code)
        .where(*_completed_sale_filters())
        .group_by(sale_year, sale_month)
        .order_by(sale_year.desc(), sale_month.desc())
        .limit(12)
        .subquery()
    )
    stmt = (
        select(recent.c.sale_year, recent.c.sale_month, recent.c.amount)
        .order_by(recent.c.sale_year, recent.c.sale_month)
    )
    return [dict(row) for row in session.execute(stmt).mappings().all()]


@router.get("/revenue-by-category")
def get_revenue_by_category(
    session: Session = Depends(get_session),
    user = Depends(get_current_user),
):
    default_rate = _default_rate(session, user)
    amount = func.coalesce(
        func.sum(
            SaleItems.subtotal
            * default_rate
            / func.coalesce(Currency.exchange_rate, default_rate)
        ),
        0,
    )
    stmt = (
        select(Category.name.label("category"), amount.label("amount"))
        .select_from(SaleItems)
        .join(Sale, Sale.id == SaleItems.sale_id)
        .join(Product, Product.id == SaleItems.product_id)
        .join(Category, Category.id == Product.category_id)
        .outerjoin(Currency, Currency.code == Sale.currency_code)
        .where(*_completed_sale_filters())
        .group_by(Category.id, Category.name)
        .order_by(amount.desc())
        .limit(8)
    )
    return [dict(row) for row in session.execute(stmt).mappings().all()]


@router.get("/low-stock-products")
def get_low_stock_products(
    session: Session = Depends(get_session),
    user = Depends(get_current_user),
):
    threshold = int(get_low_stock_warning(session, user.system_configuration_id))
    default_rate = _default_rate(session, user)
    stock_quantity = func.coalesce(func.sum(WarehouseStock.qty), 0)

    stmt = (
        select(
            Product.id.label("id"),
            Product.name.label("product_name"),
            (
                Product.sale_price * default_rate / Currency.exchange_rate
            ).label("price"),
            stock_quantity.label("stock_quantity"),
        )
        .select_from(Product)
        .join(WarehouseStock, WarehouseStock.product_id == Product.id)
        .join(Currency, Currency.id == Product.currency_id)
        .group_by(
            Product.id,
            Product.name,
            Product.sale_price,
            Currency.exchange_rate,
        )
        .having(func.sum(WarehouseStock.qty) <= threshold)
        .order_by(stock_quantity.asc())
        .limit(5)
    )
    return [dict(row) for row in session.execute(stmt).mappings().all()]


@router.get("/top-selling-products")
def get_top_selling_products(
    session: Session = Depends(get_session),
    user = Depends(get_current_user),
):
    default_rate = _default_rate(session, user)
    total_sold = func.sum(SaleItems.qty)
    total_revenue = func.sum(
        SaleItems.subtotal
        * default_rate
        / func.coalesce(Currency.exchange_rate, default_rate)
    )

    stmt = (
        select(
            Product.id.label("product_id"),
            Product.name.label("product_name"),
            total_sold.label("total_sold"),
            total_revenue.label("total_revenue"),
        )
        .select_from(SaleItems)
        .join(Sale, Sale.id == SaleItems.sale_id)
        .join(Product, Product.id == SaleItems.product_id)
        .outerjoin(Currency, Currency.code == Sale.currency_code)
        .where(*_completed_sale_filters())
        .group_by(Product.id, Product.name)
        .order_by(total_sold.desc())
        .limit(10)
    )
    return [dict(row) for row in session.execute(stmt).mappings().all()]
