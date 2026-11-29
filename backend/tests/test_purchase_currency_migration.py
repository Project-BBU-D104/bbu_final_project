from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path

import sqlalchemy as sa
from alembic.migration import MigrationContext
from alembic.operations import Operations


def test_upgrade_preserves_unresolved_purchase():
    engine = sa.create_engine("sqlite://")
    with engine.begin() as connection:
        connection.exec_driver_sql("CREATE TABLE currency (id INTEGER PRIMARY KEY)")
        connection.exec_driver_sql(
            "CREATE TABLE purchases (id INTEGER PRIMARY KEY, paid_amount NUMERIC, due_amount NUMERIC)"
        )
        connection.exec_driver_sql(
            "CREATE TABLE purchase_payments (id INTEGER PRIMARY KEY, purchase_id INTEGER, "
            "currency_id INTEGER, amount NUMERIC)"
        )
        connection.exec_driver_sql("INSERT INTO currency VALUES (1), (2)")
        connection.exec_driver_sql("INSERT INTO purchases VALUES (3, 4000, 36000)")
        connection.exec_driver_sql("INSERT INTO purchase_payments VALUES (1, 3, 1, 3999), (2, 3, 2, 1)")
        path = Path(__file__).resolve().parents[1] / "alembic/versions/ca4180d60a12_purchase_invoice_currency.py"
        spec = spec_from_file_location("purchase_currency_migration", path)
        revision = module_from_spec(spec)
        spec.loader.exec_module(revision)
        with Operations.context(MigrationContext.configure(connection)):
            revision.upgrade()
            assert connection.exec_driver_sql(
                "SELECT currency_id, paid_amount, due_amount FROM purchases"
            ).one() == (None, 4000, 36000)
            assert connection.exec_driver_sql("SELECT * FROM purchase_payments ORDER BY id").all() == [
                (1, 3, 1, 3999), (2, 3, 2, 1)
            ]
            assert sa.inspect(connection).get_foreign_keys("purchases")[0]["referred_table"] == "currency"
            revision.downgrade()
        assert [c["name"] for c in sa.inspect(connection).get_columns("purchases")] == [
            "id", "paid_amount", "due_amount"
        ]
