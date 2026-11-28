"""Merge sale currency and POS checkout migrations

Revision ID: 8547459b4814
Revises: c72d9b34e610, 2cb6e932ad07
Create Date: 2026-11-28 16:54:47.740024

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


# revision identifiers, used by Alembic.
revision: str = '8547459b4814'
down_revision: Union[str, Sequence[str], None] = ('c72d9b34e610', '2cb6e932ad07')
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    """Upgrade schema."""
    pass


def downgrade() -> None:
    """Downgrade schema."""
    pass
