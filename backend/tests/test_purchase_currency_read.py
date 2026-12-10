import pytest

from app.core.cache import ORMJsonCoder
from app.crud.purchase.purchase import (
    get_all_purchases,
    get_purchase,
    get_recent_purchases,
)
from app.schemas.purchase.purchase import PurchaseRead
from test_stock_flows import (
    make_purchase,
    make_stocked_product,
    make_supplier,
    make_user,
)


@pytest.mark.parametrize("read", [get_all_purchases, get_recent_purchases, get_purchase])
def test_purchase_reads_include_currency_linked_by_id(session, seed, read):
    user, supplier = make_user(session), make_supplier(session)
    product = make_stocked_product(session, seed, qty=0)
    purchase = make_purchase(session, seed, user, supplier, product, qty=5)
    purchase.currency_code = None
    purchase.currency_symbol = None
    session.commit()

    result = read(session, purchase.id) if read is get_purchase else read(session)
    row = result if read is get_purchase else result[0]
    # The cache serializes ORM data before response-model validation.
    decoded = ORMJsonCoder.decode(ORMJsonCoder.encode(row))
    data = PurchaseRead.model_validate(decoded)
    assert data.currency_id == seed["currency"].id
    assert data.currency.code == "USD"
    assert data.currency.symbol == "$"
