"""Optional GPT signup consent; never opt in existing users."""
from alembic import op
import sqlalchemy as sa

revision = "0005"
down_revision = "0004"
branch_labels = None
depends_on = None


def upgrade():
    op.add_column("users", sa.Column("llm_coaching_consent", sa.Boolean(), nullable=False, server_default=sa.false()))
    op.add_column("users", sa.Column("llm_coaching_consented_at", sa.DateTime(timezone=True), nullable=True))
    op.add_column("users", sa.Column("llm_coaching_consent_version", sa.String(32), nullable=True))


def downgrade():
    # Roll back the app first. This drops consent metadata, not users/analyses.
    op.drop_column("users", "llm_coaching_consent_version")
    op.drop_column("users", "llm_coaching_consented_at")
    op.drop_column("users", "llm_coaching_consent")
