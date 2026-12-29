"""add permissions to role and user

Role permissions hold the module -> level map; user permissions hold
per-user overrides.

Revision ID: 9f4c2b7a1e6d
Revises: 7a2c9d4e1f30
Create Date: 2026-12-29 10:00:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = '9f4c2b7a1e6d'
down_revision: Union[str, Sequence[str], None] = '7a2c9d4e1f30'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    with op.batch_alter_table('role') as batch:
        batch.add_column(sa.Column('permissions', sa.JSON(), nullable=True))
    with op.batch_alter_table('user') as batch:
        batch.add_column(sa.Column('permissions', sa.JSON(), nullable=True))


def downgrade() -> None:
    """Downgrade schema."""
    with op.batch_alter_table('user') as batch:
        batch.drop_column('permissions')
    with op.batch_alter_table('role') as batch:
        batch.drop_column('permissions')
