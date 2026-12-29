from fastapi import APIRouter, Depends
from sqlalchemy import text
from database import engine
from app.security import require_permission

router = APIRouter(
    prefix="/api",
    tags=["Home"],
)

@router.get(
    "/recent-purchases",
    dependencies=[Depends(require_permission("purchase"))],
)
def get_recent_purchases():

    sql = text("""
        SELECT
            p.id AS purchase_id,
            p.invoice_no AS invoice_no,
            p.purchase_date AS purchase_date,
            p.currency_code AS currency_code,
            p.currency_symbol AS currency_symbol,

            p.subtotal AS subtotal,
            p.total_amount AS total_amount,
            (SELECT COALESCE(SUM(pi.qty), 0)
             FROM purchase_items pi
             WHERE pi.purchase_id = p.id) AS qty,
            sup.name AS supplier_name
        FROM purchases p

        LEFT JOIN supplier sup
            ON sup.id = p.supplier_id

        ORDER BY p.id DESC

        LIMIT 5
    """)

    with engine.connect() as conn:
        result = conn.execute(sql).mappings().all()

    return result


@router.get(
    "/recent-sales",
    dependencies=[Depends(require_permission("sale"))],
)
def get_recent_sales():
    sql = text("""
        SELECT
            s.id AS sale_id,
            s.invoice_no AS invoice_no,
            s.sale_date AS sale_date,
            s.subtotal AS subtotal,
            s.total_amount AS total_amount,
            s.currency_code AS currency_code,
            s.currency_symbol AS currency_symbol,
            cu.name AS customer_name
        FROM sales s
        LEFT JOIN customers cu
            ON cu.id = s.customer_id
        ORDER BY s.id DESC
        LIMIT 5

    """)

    with engine.connect() as conn:
        result = conn.execute(sql).mappings().all()

    return result
