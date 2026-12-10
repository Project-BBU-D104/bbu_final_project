import importlib.util
from pathlib import Path

from alembic.migration import MigrationContext
from alembic.operations import Operations
import sqlalchemy as sa


def test_approval_date_migration_preserves_approved_dates_and_allows_pending_null():
    path = Path(__file__).parents[1] / "alembic/versions/d93f781a602b_purchase_request_approval_date.py"
    spec = importlib.util.spec_from_file_location("approval_date_migration", path)
    migration = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(migration)
    engine = sa.create_engine("sqlite://")
    with engine.begin() as connection:
        connection.execute(sa.text("""
            CREATE TABLE purchase_requests (
                id INTEGER PRIMARY KEY, status VARCHAR NOT NULL,
                request_date DATETIME NOT NULL, approved_date DATETIME NOT NULL
            )
        """))
        connection.execute(sa.text("""
            INSERT INTO purchase_requests VALUES
            (1, 'pending', '2026-12-01', '2026-12-02'),
            (2, 'Approved', '2026-12-01', '2026-12-03'),
            (3, 'rejected', '2026-12-01', '2026-12-04')
        """))
        with Operations.context(MigrationContext.configure(connection)):
            migration.upgrade()
            rows = connection.execute(sa.text(
                "SELECT approved_date FROM purchase_requests ORDER BY id"
            )).scalars().all()
            assert rows == [None, "2026-12-03", None]
            assert next(
                column for column in sa.inspect(connection).get_columns("purchase_requests")
                if column["name"] == "approved_date"
            )["nullable"]

            migration.downgrade()
            dates = connection.execute(sa.text(
                "SELECT approved_date FROM purchase_requests ORDER BY id"
            )).scalars().all()
            assert dates == ["2026-12-01", "2026-12-03", "2026-12-01"]
