"""Record the original currency on new supplier invoices."""

from alembic import op
import sqlalchemy as sa

revision = "ca4180d60a12"
down_revision = "8547459b4814"
branch_labels = None
depends_on = None


def upgrade():
    with op.batch_alter_table("purchases") as batch:
        batch.add_column(sa.Column("currency_id", sa.Integer(), nullable=True))
        batch.create_index("ix_purchases_currency_id", ["currency_id"])
        batch.create_foreign_key(
            "fk_purchases_currency", "currency", ["currency_id"], ["id"], ondelete="RESTRICT"
        )


def downgrade():
    with op.batch_alter_table("purchases") as batch:
        batch.drop_constraint("fk_purchases_currency", type_="foreignkey")
        batch.drop_index("ix_purchases_currency_id")
        batch.drop_column("currency_id")
