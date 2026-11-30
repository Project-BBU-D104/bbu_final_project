"""Preserve cents in purchase balances and restore recorded payment credits."""
from alembic import op
import sqlalchemy as sa

revision = "b374d1ac8902"
down_revision = "a491b8c72d30"
branch_labels = None
depends_on = None


def upgrade():
    with op.batch_alter_table("purchases") as batch:
        for name in ("paid_amount", "due_amount"):
            batch.alter_column(name, existing_type=sa.Numeric(10, 0),
                               type_=sa.Numeric(12, 2), existing_nullable=False)

    op.execute("""
        UPDATE purchases p
        JOIN (
            SELECT purchase_id,
                   SUM(COALESCE(purchase_currency_amount, CAST(amount AS DECIMAL(18,2)))) AS credited
            FROM purchase_payments
            WHERE LOWER(TRIM(status)) = 'completed'
            GROUP BY purchase_id
            HAVING COUNT(purchase_currency_amount) > 0
        ) payments ON payments.purchase_id = p.id
        SET p.paid_amount = p.initial_paid_amount + payments.credited,
            p.due_amount = GREATEST(0, p.total_amount - p.initial_paid_amount - payments.credited),
            p.payment_status = CASE
                WHEN p.initial_paid_amount + payments.credited <= 0 THEN 'unpaid'
                WHEN p.initial_paid_amount + payments.credited >= p.total_amount THEN 'paid'
                ELSE 'partial' END
    """)


def downgrade():
    with op.batch_alter_table("purchases") as batch:
        for name in ("paid_amount", "due_amount"):
            batch.alter_column(name, existing_type=sa.Numeric(12, 2),
                               type_=sa.Numeric(10, 0), existing_nullable=False)
