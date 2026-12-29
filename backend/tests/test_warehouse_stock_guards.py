from datetime import datetime, timezone

import pytest
from fastapi import HTTPException
from sqlalchemy import update
from sqlmodel import select

from app.crud.product_transfer.product_transfer import create_product_transfer
from app.crud.sale.sale import create_sale
from app.crud.stock.stock_adjustment import create_stock_adjustment
from app.crud.warehouse.warehouse_stock import (
    create_warehouse_stock, delete_warehouse_stock, update_warehouse_stock,
)
from app.models.warehouse_stock import WarehouseStock
from app.schemas.product_transfer.product_transfer import ProductTransferCreate
from app.schemas.stock.stock_adjustment import StockAdjustmentCreate
from app.schemas.warehouse.warehouse_stock import WarehouseStockCreate, WarehouseStockUpdate
from test_stock_flows import (
    make_customer, make_purchase, make_stocked_product, make_supplier, make_user, sale_payload,
)


@pytest.mark.parametrize("invalid", ["nonzero", "duplicate", "empty"])
def test_assignment_batch_is_zero_only_and_atomic(session, seed, invalid):
    first = make_stocked_product(session, seed, 0)
    second = make_stocked_product(session, seed, 0, name="Tea", barcode="456")
    warehouse_id = seed["warehouse_b"].id
    first_row = dict(product_id=first.id, qty=0)
    items = {
        "nonzero": [first_row, dict(product_id=second.id, qty=1)],
        "duplicate": [first_row, first_row],
        "empty": [],
    }[invalid]
    with pytest.raises(HTTPException):
        create_warehouse_stock(session, WarehouseStockCreate(warehouse_id=warehouse_id, items=items))
    session.commit()
    query = select(WarehouseStock).where(WarehouseStock.warehouse_id == warehouse_id)
    assert session.exec(query).all() == []

    created = create_warehouse_stock(session, WarehouseStockCreate(
        warehouse_id=warehouse_id, items=[first_row, dict(product_id=second.id, qty=0)],
    ))
    assert [row.qty for row in created] == [0, 0]
    with pytest.raises(HTTPException):
        create_warehouse_stock(session, WarehouseStockCreate(warehouse_id=warehouse_id, items=[first_row]))
    assert len(session.exec(query).all()) == 2


def test_balance_put_is_idempotent_only(session, seed):
    product = make_stocked_product(session, seed, 7)
    second = make_stocked_product(session, seed, 0, name="Tea", barcode="456")
    a, b = seed["warehouse_a"].id, seed["warehouse_b"].id
    stock = session.exec(select(WarehouseStock).where(WarehouseStock.product_id == product.id)).one()
    row_id, product_id = stock.id, product.id
    item = dict(product_id=product_id, qty=7)
    same = WarehouseStockUpdate(warehouse_id=a, items=[item])
    assert update_warehouse_stock(session, row_id, same).id == row_id

    for warehouse_id, items in [(a, [dict(item, qty=8)]), (b, [item]),
                                (a, [dict(item, product_id=second.id)])]:
        with pytest.raises(HTTPException) as error:
            update_warehouse_stock(session, row_id, WarehouseStockUpdate(warehouse_id=warehouse_id, items=items))
        assert error.value.status_code == 409
        assert "transfer" in error.value.detail.lower()
    for items in [[], [item, item]]:
        with pytest.raises(HTTPException) as error:
            update_warehouse_stock(session, row_id, WarehouseStockUpdate(warehouse_id=a, items=items))
        assert error.value.status_code == 400
    with pytest.raises(HTTPException) as error:
        update_warehouse_stock(session, 9999, same)
    assert error.value.status_code == 404
    session.expire_all()
    assert (stock.product_id, stock.warehouse_id, stock.qty) == (product_id, a, 7)


@pytest.mark.parametrize("qty", [3, -1])
def test_delete_rechecks_current_balance(session, seed, qty):
    make_stocked_product(session, seed, 0)
    row = session.exec(select(WarehouseStock)).one()
    row_id = row.id
    with session.get_bind().begin() as connection:
        connection.execute(update(WarehouseStock).where(WarehouseStock.id == row_id).values(qty=qty))
    assert row.qty == 0
    with pytest.raises(HTTPException) as error:
        delete_warehouse_stock(session, row_id)
    assert error.value.status_code == 409
    session.expire_all()
    assert session.get(WarehouseStock, row_id).qty == qty


def test_delete_unused_zero_assignment(session, seed):
    make_stocked_product(session, seed, 0)
    row_id = session.exec(select(WarehouseStock)).one().id
    assert delete_warehouse_stock(session, row_id).id == row_id
    with pytest.raises(HTTPException) as error:
        delete_warehouse_stock(session, row_id)
    assert error.value.status_code == 404


@pytest.mark.parametrize("history", ["purchase", "sold receipt", "sale", "legacy sale", "transfer", "adjustment"])
def test_zero_assignment_preserves_stock_history(session, seed, history):
    product = make_stocked_product(session, seed, 0 if history in ("purchase", "sold receipt") else 1)
    a, b = seed["warehouse_a"].id, seed["warehouse_b"].id
    user = make_user(session, seed)
    if history in ("purchase", "sold receipt"):
        make_purchase(session, seed, user, make_supplier(session), product, 1)
        if history == "sold receipt":
            create_sale(session, sale_payload(user.id, make_customer(session).id, product.id, 1, a))
    elif history in ("sale", "legacy sale"):
        sale = create_sale(session, sale_payload(user.id, make_customer(session).id, product.id, 1, a))
        if history == "legacy sale":
            sale.warehouse_id = None
    elif history == "transfer":
        create_product_transfer(session, ProductTransferCreate(
            from_warehouse_id=a, to_warehouse_id=b, transfer_date=datetime.now(timezone.utc),
            product_transfer_items=[dict(product_id=product.id, qty=1)],
        ))
    else:
        create_stock_adjustment(session, StockAdjustmentCreate(
            user_id=user.id, product_id=product.id, warehouse_id=a,
            adjustment_type="decrease", source_type="damage", qty=1,
            reason="Damaged", reference_no="",
        ))
    rows = session.exec(select(WarehouseStock)).all()
    if history == "purchase":
        rows[0].qty = 0
    if history == "transfer":
        next(row for row in rows if row.warehouse_id == b).qty = 0
    row_ids = [row.id for row in rows]
    session.commit()
    for row_id in row_ids:
        assert session.get(WarehouseStock, row_id).qty == 0
        with pytest.raises(HTTPException) as error:
            delete_warehouse_stock(session, row_id)
        assert error.value.status_code == 409
        assert session.get(WarehouseStock, row_id).qty == 0
