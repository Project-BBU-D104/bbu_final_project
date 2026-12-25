import pytest
from sqlalchemy.pool import StaticPool
from sqlmodel import Session, SQLModel, create_engine, select

import app.models  # noqa: F401  (registers every table on SQLModel.metadata)
from app.models import (
    AuditLogs,
    Product,
    Purchase,
    PurchasePayment,
    Sale,
    StockAdjustment,
    WarehouseStock,
)
from app.seeders import create_admin_user, create_default_data
from app.seeders import create_test_data as seeder


@pytest.fixture
def seeded_engine(monkeypatch):
    engine = create_engine(
        "sqlite://",
        connect_args={"check_same_thread": False},
        poolclass=StaticPool,
    )
    SQLModel.metadata.create_all(engine)
    for module in (create_default_data, create_admin_user, seeder):
        monkeypatch.setattr(module, "engine", engine)
    create_default_data.create_default_data()
    create_admin_user.create_admin_user()
    seeder.create_test_data()
    return engine


def test_tables_populated(seeded_engine):
    with Session(seeded_engine) as session:
        assert len(session.exec(select(Product)).all()) == len(seeder.PRODUCTS)
        assert len(session.exec(select(Purchase)).all()) == len(seeder.PURCHASES)
        assert len(session.exec(select(Sale)).all()) == len(seeder.SALES)
        assert session.exec(select(AuditLogs)).first() is not None

        purchases = session.exec(select(Purchase)).all()
        assert all(p.currency_code == "USD" for p in purchases)
        sales = session.exec(select(Sale)).all()
        assert all(s.warehouse_id is not None for s in sales)

        # Unpaid purchases have no payment row; paid ones are positive.
        payments = session.exec(select(PurchasePayment)).all()
        assert all(payment.amount > 0 for payment in payments)
        assert len(payments) == sum(1 for p in purchases if p.paid_amount > 0)

        stocks = session.exec(select(WarehouseStock)).all()
        assert len(stocks) == len(seeder.PRODUCTS) * 2
        assert all(stock.qty > 0 for stock in stocks)


def test_rerun_is_idempotent(seeded_engine):
    models = (Product, Purchase, Sale, AuditLogs, WarehouseStock)
    with Session(seeded_engine) as session:
        before = {model: len(session.exec(select(model)).all()) for model in models}

    seeder.create_test_data()

    with Session(seeded_engine) as session:
        for model, count in before.items():
            assert len(session.exec(select(model)).all()) == count


def test_adjustments_record_real_before_after(seeded_engine):
    with Session(seeded_engine) as session:
        for adjustment in session.exec(select(StockAdjustment)).all():
            sign = adjustment.qty if adjustment.adjustment_type == "increase" else -adjustment.qty
            assert adjustment.previous_qty > 0
            assert adjustment.new_qty == max(0, adjustment.previous_qty + sign)
