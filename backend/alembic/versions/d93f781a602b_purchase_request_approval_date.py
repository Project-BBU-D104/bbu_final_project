"""Allow requests to have no approval date until approved."""
from alembic import op
import sqlalchemy as sa

revision = "d93f781a602b"
down_revision = "c843ef0db921"
branch_labels = None
depends_on = None


def upgrade():
    with op.batch_alter_table("purchase_requests") as batch:
        batch.alter_column(
            "approved_date", existing_type=sa.DateTime(), nullable=True,
            existing_nullable=False,
        )
    op.execute("""
        UPDATE purchase_requests SET approved_date = NULL
        WHERE LOWER(TRIM(status)) != 'approved'
    """)


def downgrade():
    op.execute("""
        UPDATE purchase_requests SET approved_date = request_date
        WHERE approved_date IS NULL
    """)
    with op.batch_alter_table("purchase_requests") as batch:
        batch.alter_column(
            "approved_date", existing_type=sa.DateTime(), nullable=False,
            existing_nullable=True,
        )
