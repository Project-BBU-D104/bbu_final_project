"""Record the warehouse used for new sales.

Revision ID: f2a41b6d98c0
Revises: e5a4b9c02f31
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

revision: str = "f2a41b6d98c0"
down_revision: Union[str, Sequence[str], None] = "e5a4b9c02f31"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    with op.batch_alter_table("sales") as batch:
        batch.add_column(sa.Column("warehouse_id", sa.Integer(), nullable=True))
        batch.create_foreign_key(
            "fk_sales_warehouse_id", "warehouses", ["warehouse_id"], ["id"]
        )


def downgrade() -> None:
    with op.batch_alter_table("sales") as batch:
        batch.drop_constraint("fk_sales_warehouse_id", type_="foreignkey")
        batch.drop_column("warehouse_id")
