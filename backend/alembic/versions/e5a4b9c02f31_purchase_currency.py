"""Record the configured currency used for each new purchase.

Revision ID: e5a4b9c02f31
Revises: c72d9b34e610
"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa

revision: str = "e5a4b9c02f31"
down_revision: Union[str, Sequence[str], None] = "c72d9b34e610"
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    with op.batch_alter_table("purchases") as batch:
        batch.add_column(sa.Column("currency_id", sa.Integer(), nullable=True))
        batch.add_column(sa.Column("currency_code", sa.String(length=255), nullable=True))
        batch.add_column(sa.Column("currency_symbol", sa.String(length=255), nullable=True))
        batch.create_foreign_key("fk_purchases_currency_id", "currency", ["currency_id"], ["id"])


def downgrade() -> None:
    with op.batch_alter_table("purchases") as batch:
        batch.drop_constraint("fk_purchases_currency_id", type_="foreignkey")
        batch.drop_column("currency_symbol")
        batch.drop_column("currency_code")
        batch.drop_column("currency_id")
