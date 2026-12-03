from alembic import op

revision = "0005_mutation_receipt_retention"
down_revision = "0004_backend_state"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
        UPDATE backend_internal.mutation_receipts
        SET expires_at = statement_timestamp() + INTERVAL '7 days'
        WHERE expires_at IS NULL
    """)
    op.execute("""
        DO $$
        BEGIN
            IF to_regclass('backend_internal.idx_backend_internal_mutation_receipts_user_id')
                   IS NULL THEN
                ALTER INDEX IF EXISTS backend_internal.mutation_receipts_user_id_idx
                    RENAME TO idx_backend_internal_mutation_receipts_user_id;
            END IF;
            IF to_regclass('backend_internal.idx_backend_internal_mutation_receipts_expires_at')
                   IS NULL THEN
                ALTER INDEX IF EXISTS backend_internal.mutation_receipts_expires_at_idx
                    RENAME TO idx_backend_internal_mutation_receipts_expires_at;
            END IF;
        END
        $$
    """)


def downgrade() -> None:
    # Expiry dates and canonical index names are also valid at revision 0004.
    pass
