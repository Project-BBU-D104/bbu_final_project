"""Keep fractional purchase costs and converted totals."""
from alembic import op
import sqlalchemy as sa

revision = "c843ef0db921"
down_revision = "b374d1ac8902"
branch_labels = None
depends_on = None


def _change_precision(old, new):
    for table, columns in (
        ("purchases", ("subtotal", "total_amount", "tax_amount", "discount_amount")),
        ("purchase_items", ("subtotal", "cost_price")),
    ):
        with op.batch_alter_table(table) as batch:
            for name in columns:
                batch.alter_column(name, existing_type=old, type_=new, existing_nullable=False)


def upgrade():
    _change_precision(sa.Numeric(10, 0), sa.Numeric(12, 2))


def downgrade():
    _change_precision(sa.Numeric(12, 2), sa.Numeric(10, 0))
