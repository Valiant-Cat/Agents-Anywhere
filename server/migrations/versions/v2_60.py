"""Persist delegation task lifecycle and parent/child linkage."""

import sqlalchemy as sa
from alembic import op

revision = "v2_60"
down_revision = "v2_59"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.create_table(
        "delegation_tasks",
        sa.Column("id", sa.Text(), primary_key=True),
        sa.Column("user_id", sa.Text(), nullable=False),
        sa.Column("parent_session_id", sa.Text()),
        sa.Column("child_session_id", sa.Text()),
        sa.Column("operation_id", sa.Text(), nullable=False, unique=True),
        sa.Column("connector_id", sa.Text(), nullable=False),
        sa.Column("runtime_id", sa.Text(), nullable=False),
        sa.Column("project_key", sa.Text(), nullable=False),
        sa.Column("capabilities", sa.JSON(), nullable=False),
        sa.Column("content_hash", sa.Text(), nullable=False),
        sa.Column("status", sa.Text(), nullable=False),
        sa.Column("result", sa.JSON()),
        sa.Column("error", sa.JSON()),
        sa.Column("created_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("updated_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("completed_at", sa.DateTime(timezone=True)),
    )
    op.create_index("idx_delegation_tasks_parent", "delegation_tasks", ["parent_session_id", "created_at"])
    op.create_index("idx_delegation_tasks_child", "delegation_tasks", ["child_session_id"])


def downgrade() -> None:
    op.drop_index("idx_delegation_tasks_child", table_name="delegation_tasks")
    op.drop_index("idx_delegation_tasks_parent", table_name="delegation_tasks")
    op.drop_table("delegation_tasks")
