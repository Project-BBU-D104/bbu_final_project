"""add is_walk_in to customers

Marks the single system-managed walk-in customer row.

Revision ID: 4b8e2f1c9a7d
Revises: e3c7a1b9d4f2
Create Date: 2026-12-25 12:00:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = '4b8e2f1c9a7d'
down_revision: Union[str, Sequence[str], None] = 'e3c7a1b9d4f2'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    with op.batch_alter_table('customers') as batch:
        batch.add_column(
            sa.Column(
                'is_walk_in',
                sa.Boolean(),
                nullable=False,
                server_default=sa.sql.false(),
            )
        )


def downgrade() -> None:
    """Downgrade schema."""
    with op.batch_alter_table('customers') as batch:
        batch.drop_column('is_walk_in')
