from alembic import op

revision = "0007_challenge_reward_points"
down_revision = "0006_shop_media"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
        ALTER TABLE shared_forest_challenges
        ADD COLUMN IF NOT EXISTS reward_points INTEGER NOT NULL DEFAULT 50
            CHECK (reward_points > 0)
    """)


def downgrade() -> None:
    op.execute("ALTER TABLE shared_forest_challenges DROP COLUMN IF EXISTS reward_points")
