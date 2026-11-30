"""Store the amount credited in the purchase currency."""
from alembic import op
import sqlalchemy as sa

revision = "a491b8c72d30"
down_revision = "f2a41b6d98c0"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("purchase_payments", sa.Column("purchase_currency_amount", sa.Numeric(18, 2)))


def downgrade():
    op.drop_column("purchase_payments", "purchase_currency_amount")
