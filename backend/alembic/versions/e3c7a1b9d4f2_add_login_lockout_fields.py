"""add login lockout fields to user

Tracks failed login attempts and escalating lockouts on the user row.

Revision ID: e3c7a1b9d4f2
Revises: d93f781a602b
Create Date: 2026-12-25 10:00:00.000000

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = 'e3c7a1b9d4f2'
down_revision: Union[str, Sequence[str], None] = 'd93f781a602b'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    with op.batch_alter_table('user') as batch:
        batch.add_column(
            sa.Column(
                'failed_login_attempts',
                sa.Integer(),
                nullable=False,
                server_default='0',
            )
        )
        batch.add_column(
            sa.Column(
                'lockout_count',
                sa.Integer(),
                nullable=False,
                server_default='0',
            )
        )
        batch.add_column(sa.Column('locked_until', sa.DateTime(), nullable=True))


def downgrade() -> None:
    """Downgrade schema."""
    with op.batch_alter_table('user') as batch:
        batch.drop_column('locked_until')
        batch.drop_column('lockout_count')
        batch.drop_column('failed_login_attempts')
