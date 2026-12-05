"""Preserve consent history without changing existing accounts or analyses."""
from alembic import op
import sqlalchemy as sa

revision = "0006"
down_revision = "0005"
branch_labels = None
depends_on = None


def upgrade():
    op.create_table("coaching_consent_events",
        sa.Column("id", sa.String(32), primary_key=True),
        sa.Column("user_id", sa.String(), sa.ForeignKey("users.id"), nullable=False),
        sa.Column("consent", sa.Boolean(), nullable=False),
        sa.Column("notice_version", sa.String(32), nullable=True),
        sa.Column("recorded_at", sa.DateTime(timezone=True), nullable=False),
        sa.Column("source", sa.String(24), nullable=False))
    op.create_index("ix_coaching_consent_events_user_id", "coaching_consent_events", ["user_id"])
    if op.get_bind().dialect.name == "postgresql":
        op.execute("ALTER TABLE coaching_consent_events ENABLE ROW LEVEL SECURITY")
        op.execute("""DO $$ BEGIN
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='anon') THEN
                REVOKE ALL ON coaching_consent_events FROM anon;
            END IF;
            IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname='authenticated') THEN
                REVOKE ALL ON coaching_consent_events FROM authenticated;
            END IF;
        END $$;""")


def downgrade():
    # Removes event history only. Current consent fields and accounts remain.
    op.drop_table("coaching_consent_events")
