"""Add short-lived delegation dispatch reservations."""

import sqlalchemy as sa
from alembic import op

revision = "v2_59"
down_revision = "v2_58"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "delegation_reservations",
        sa.Column("id", sa.Text(), primary_key=True),
        sa.Column("user_id", sa.Text(), nullable=False),
        sa.Column("connector_id", sa.Text(), sa.ForeignKey("connectors.id", ondelete="CASCADE"), nullable=False),
        sa.Column("runtime_id", sa.Text(), nullable=False),
        sa.Column("operation_id", sa.Text(), nullable=False, unique=True),
        sa.Column("session_id", sa.Text()),
        sa.Column("status", sa.Text(), nullable=False),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("expires_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
    )
    op.create_index(
        "idx_delegation_reservations_capacity",
        "delegation_reservations",
        ["connector_id", "status", "expires_at"],
    )


def downgrade() -> None:
    op.drop_index("idx_delegation_reservations_capacity", table_name="delegation_reservations")
    op.drop_table("delegation_reservations")
