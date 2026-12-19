from alembic import op

revision = "0006_shop_media"
down_revision = "0005_mutation_receipt_retention"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
        CREATE TABLE IF NOT EXISTS shop_media (
            key VARCHAR(120) PRIMARY KEY,
            content_type VARCHAR(64) NOT NULL,
            data BYTEA NOT NULL,
            size_bytes INTEGER NOT NULL CHECK (size_bytes > 0),
            updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
        )
    """)


def downgrade() -> None:
    op.execute("DROP TABLE IF EXISTS shop_media")
