"""add source_type to stock_adjustments

Revision ID: 7a2c9d4e1f30
Revises: 4b8e2f1c9a7d
Create Date: 2026-12-27 12:00:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = '7a2c9d4e1f30'
down_revision: Union[str, Sequence[str], None] = '4b8e2f1c9a7d'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    with op.batch_alter_table('stock_adjustments') as batch:
        batch.add_column(
            sa.Column(
                'source_type',
                sa.String(32),
                nullable=False,
                server_default='other',
            )
        )


def downgrade() -> None:
    """Downgrade schema."""
    with op.batch_alter_table('stock_adjustments') as batch:
        batch.drop_column('source_type')
