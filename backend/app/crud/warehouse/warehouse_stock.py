from sqlalchemy import or_
from sqlmodel import Session, select
from app.models.product import Product
from app.models.product_transfer import ProductTransfer
from app.models.product_transfer_item import ProductTransferItem
from app.models.purchase import Purchase
from app.models.purchase_item import PurchaseItem
from app.models.sale import Sale
from app.models.sale_items import SaleItems
from app.models.stock_adjustment import StockAdjustment
from app.models.warehouse import Warehouse
from app.models.warehouse_stock import WarehouseStock
from app.schemas.warehouse.warehouse_stock import WarehouseStockCreate, WarehouseStockUpdate

from fastapi import HTTPException

def get_stock_by_product_and_warehouse(
    session: Session,
    warehouse_id: int,
    product_id: int,
    *,
    lock: bool = False,
) -> WarehouseStock:
    query = (
        select(WarehouseStock)
        .where(
            WarehouseStock.warehouse_id == warehouse_id,
            WarehouseStock.product_id == product_id,
        )
        .order_by(WarehouseStock.id).limit(2)
    )
    if lock:
        query = query.with_for_update().execution_options(populate_existing=True)
    rows = session.exec(query).all()
    if not rows:
        raise HTTPException(404, "Product not found in warehouse.")
    if len(rows) > 1:
        raise HTTPException(
            409, f"Multiple stock rows for product {product_id} in warehouse {warehouse_id}. Review the balances."
        )
    return rows[0]


def check_product_in_warehouse(
    session: Session,
    warehouse_id: int,
    product_id: int,
):
    stock = session.exec(
        select(WarehouseStock).where(
            WarehouseStock.warehouse_id == warehouse_id,
            WarehouseStock.product_id == product_id,
        )
    ).first()

    if stock is None:
        raise HTTPException(
            status_code=400,
            detail="Product is not assigned to this warehouse."
        )

    return stock


def create_warehouse_stock(session: Session, warehouse_stock: WarehouseStockCreate):
    warehouse_id = warehouse_stock.warehouse_id
    items = warehouse_stock.items
    try:
        if not items:
            raise HTTPException(400, "Select at least one product to assign.")
        if any(item.qty != 0 for item in items):
            raise HTTPException(409, "Assignments start at zero. Use a stock adjustment to correct a balance.")
        product_ids = {item.product_id for item in items}
        if len(product_ids) != len(items):
            raise HTTPException(400, "A product can only be assigned once in a batch.")
        if session.get(Warehouse, warehouse_id) is None:
            raise HTTPException(404, "Warehouse not found.")

        for product_id in sorted(product_ids):
            if session.get(Product, product_id, with_for_update=True, populate_existing=True) is None:
                raise HTTPException(404, f"Product {product_id} not found.")
            existing_id = session.exec(
                select(WarehouseStock.id)
                .where(WarehouseStock.warehouse_id == warehouse_id, WarehouseStock.product_id == product_id)
                .limit(1).with_for_update()
            ).first()
            if existing_id is not None:
                raise HTTPException(400, f"Product ID {product_id} already exists in this warehouse")

        stocks = [
            WarehouseStock(warehouse_id=warehouse_id, product_id=item.product_id, qty=0)
            for item in items
        ]
        session.add_all(stocks)
        session.commit()
    except Exception:
        session.rollback()
        raise
    for stock in stocks:
        session.refresh(stock)
    return stocks

def get_all_warehouse_stock(session: Session):
    return session.exec(select(WarehouseStock)).all()

def get_warehouse_stock(session: Session, warehouse_stock_id: int):
    return session.get(WarehouseStock, warehouse_stock_id)

def _locked_stock(session: Session, warehouse_stock_id: int) -> WarehouseStock:
    stock = session.get(WarehouseStock, warehouse_stock_id, with_for_update=True, populate_existing=True)
    if stock is None:
        raise HTTPException(404, "Warehouse stock not found.")
    return stock


def update_warehouse_stock(
    session: Session, warehouse_stock_id: int, warehouse_stock: WarehouseStockUpdate,
):
    try:
        stock = _locked_stock(session, warehouse_stock_id)
        if len(warehouse_stock.items) != 1:
            raise HTTPException(400, "Provide exactly one product for this assignment.")
        item = warehouse_stock.items[0]
        if (warehouse_stock.warehouse_id, item.product_id, item.qty) != (
            stock.warehouse_id, stock.product_id, stock.qty,
        ):
            raise HTTPException(409, "Use a stock transfer to move units or a stock adjustment to correct a balance.")
        session.commit()
    except Exception:
        session.rollback()
        raise
    return stock


def _stock_history(session: Session, stock: WarehouseStock) -> str | None:
    product_id, warehouse_id = stock.product_id, stock.warehouse_id
    queries = (
        ("purchase receipt", select(PurchaseItem.id).join(Purchase).where(
            PurchaseItem.product_id == product_id, Purchase.warehouse_id == warehouse_id,
        )),
        ("sale", select(SaleItems.id).join(Sale).where(
            SaleItems.product_id == product_id,
            or_(Sale.warehouse_id == warehouse_id, Sale.warehouse_id.is_(None)),
        )),
        ("stock transfer", select(ProductTransferItem.id).join(ProductTransfer).where(
            ProductTransferItem.product_id == product_id,
            or_(ProductTransfer.from_warehouse_id == warehouse_id,
                ProductTransfer.to_warehouse_id == warehouse_id),
        )),
        ("stock adjustment", select(StockAdjustment.id).where(
            StockAdjustment.product_id == product_id, StockAdjustment.warehouse_id == warehouse_id,
        )),
    )
    for history, query in queries:
        # A locking read also sees history committed after the transaction's snapshot.
        if session.exec(query.limit(1).with_for_update(read=True)).first() is not None:
            return history
    return None


def delete_warehouse_stock(session: Session, warehouse_stock_id: int):
    try:
        stock = _locked_stock(session, warehouse_stock_id)
        if stock.qty != 0:
            raise HTTPException(
                409, f"This assignment still has {stock.qty} units. "
                "Use a stock transfer to move units or a stock adjustment to correct the balance.",
            )
        history = _stock_history(session, stock)
        if history:
            raise HTTPException(409, f"This assignment is needed by a recorded {history}.")
        session.delete(stock)
        session.commit()
    except Exception:
        session.rollback()
        raise
    return stock

def increase_stock(
    session: Session,
    product_id: int,
    warehouse_id: int,
    qty: int,
):
    """
    Increase warehouse stock after purchase.
    """

    qty = int(qty)

    stock = session.exec(
        select(WarehouseStock).where(
            WarehouseStock.product_id == product_id,
            WarehouseStock.warehouse_id == warehouse_id,
        )
    ).first()

    if stock:
        stock.qty += qty
    else:
        stock = WarehouseStock(
            product_id=product_id,
            warehouse_id=warehouse_id,
            qty=qty,
        )
        session.add(stock)

    return stock


def decrease_stock(
    session: Session,
    product_id: int,
    warehouse_id: int,
    qty: int,
):
    stock = session.exec(
        select(WarehouseStock).where(
            WarehouseStock.product_id == product_id,
            WarehouseStock.warehouse_id == warehouse_id,
        )
    ).first()

    if stock is None:
        raise ValueError("Stock not found.")

    if stock.qty < qty:
        raise ValueError("Insufficient stock.")

    stock.qty -= qty

    return stock
