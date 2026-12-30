"""Store user-managed delegation registration on each Connector."""

import sqlalchemy as sa
from alembic import op

revision = "v2_58"
down_revision = "v2_57"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("connectors", sa.Column("delegation_settings", sa.JSON()))


def downgrade() -> None:
    op.drop_column("connectors", "delegation_settings")
