from typing import Annotated
from fastapi import APIRouter, Depends
from sqlmodel import Session, select
from app.crud.sale.pricing import pos_currency, pos_unit_price
from app.models import Currency, User
from app.security import get_current_user
from sqlalchemy import text
from database import engine

router = APIRouter(
    prefix="/api/product-category",
    tags=["Product Category"]
)

@router.get("/")
def get_product_category(user: Annotated[User, Depends(get_current_user)] = None):

    sql = text("""
        SELECT
            c.id AS category_id,
            c.name AS category_name,
            p.id AS product_id,
            p.name AS product_name,
            p.photo,
            p.sale_price,
            p.currency_id,
            p.barcode,
            w.id AS warehouse_id,
            w.name AS warehouse_name,
            COALESCE(SUM(ws.qty), 0) AS qty
           
        FROM categories c
        JOIN product p
            ON p.category_id = c.id
        JOIN warehouse_stock ws
            ON ws.product_id = p.id
        JOIN warehouses w ON w.id = ws.warehouse_id
        GROUP BY
            c.id,
            c.name,
            p.id,
            p.name,
            p.photo,
            p.sale_price,
            p.currency_id, p.barcode, w.id, w.name
        ORDER BY c.id, p.id, w.id
    """)

    with Session(engine) as session:
        result = session.execute(sql).mappings().all()
        if not result:
            return []
        target = pos_currency(session, user.system_configuration_id if user else None)
        currencies = {row.id: row for row in session.exec(select(Currency)).all()}
        display_currency = {"id": target.id, "code": target.code, "symbol": target.symbol}

    categories = {}
    products = {}

    for row in result:
        category_id = row["category_id"]

        if category_id not in categories:
            categories[category_id] = {
                "id": category_id,
                "name": row["category_name"],
                "products": []
            }

        if row["product_id"] not in products:
            source = currencies[row["currency_id"]]
            product = {
                "id": row["product_id"],
                "name": row["product_name"],
                "photo": row["photo"],
                "sale_price": row["sale_price"],
                "pos_price": pos_unit_price(row["sale_price"], source, target),
                "pos_currency": display_currency,
                "currency_id": source.id,
                "currency": {"id": source.id, "name": source.name, "code": source.code, "symbol": source.symbol},
                "barcode": row["barcode"],
                "qty": 0,
                "warehouse_availability": [],
            }
            products[row["product_id"]] = product
            categories[category_id]["products"].append(product)
        product = products[row["product_id"]]
        qty = int(row["qty"])
        product["qty"] += qty
        product["warehouse_availability"].append({
            "warehouse_id": row["warehouse_id"],
            "warehouse_name": row["warehouse_name"],
            "qty": qty,
        })

    return list(categories.values())
