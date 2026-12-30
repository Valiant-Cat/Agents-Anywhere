"""Store expiring Connector delegation capacity reports."""

import sqlalchemy as sa
from alembic import op

revision = "v2_57"
down_revision = "v2_56"
branch_labels = None
depends_on = None


def upgrade() -> None:
    if not sa.inspect(op.get_bind()).has_table("delegation_reports"):
        op.create_table(
            "delegation_reports",
            sa.Column("connector_id", sa.Text(), sa.ForeignKey("connectors.id", ondelete="CASCADE"), primary_key=True),
            sa.Column("observed_at", sa.DateTime(timezone=True), nullable=False),
            sa.Column("report", sa.JSON(), nullable=False),
        )


def downgrade() -> None:
    op.drop_table("delegation_reports")
