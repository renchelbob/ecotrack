from alembic import op

revision = "0004_backend_state"
down_revision = "0003_backfill_forest_progress"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("CREATE SCHEMA IF NOT EXISTS backend_internal")
    op.execute("""
        CREATE TABLE IF NOT EXISTS backend_internal.mutation_receipts (
            scope text NOT NULL,
            key uuid NOT NULL,
            operation text NOT NULL,
            payload_hash bytea NOT NULL,
            response bytea NOT NULL,
            user_id uuid REFERENCES public.users(id) ON DELETE CASCADE,
            expires_at timestamptz,
            PRIMARY KEY (scope, key)
        )
    """)
    op.execute("""
        CREATE INDEX IF NOT EXISTS idx_backend_internal_mutation_receipts_user_id
            ON backend_internal.mutation_receipts (user_id)
    """)
    op.execute("""
        CREATE INDEX IF NOT EXISTS idx_backend_internal_mutation_receipts_expires_at
            ON backend_internal.mutation_receipts (expires_at)
            WHERE expires_at IS NOT NULL
    """)
    op.execute("""
        CREATE TABLE IF NOT EXISTS backend_internal.order_balances (
            order_id uuid PRIMARY KEY REFERENCES public.shop_orders(id) ON DELETE CASCADE,
            remaining_balance integer NOT NULL CHECK (remaining_balance >= 0)
        )
    """)
    op.execute("""
        INSERT INTO backend_internal.order_balances (order_id, remaining_balance)
        SELECT o.id, GREATEST(0, l.balance)::integer
        FROM (
            SELECT id, sum(points_delta) OVER (
                PARTITION BY user_id ORDER BY created_at, id ROWS UNBOUNDED PRECEDING
            ) AS balance
            FROM public.point_ledger
        ) l JOIN public.shop_orders o ON o.ledger_entry_id = l.id
        ON CONFLICT (order_id) DO NOTHING
    """)
    op.execute("""
        CREATE TABLE IF NOT EXISTS backend_internal.step_sync_days (
            summary_id uuid PRIMARY KEY
                REFERENCES public.daily_step_summaries(id) ON DELETE CASCADE
        )
    """)
    op.execute("""
        INSERT INTO backend_internal.step_sync_days (summary_id)
        SELECT id FROM public.daily_step_summaries
        WHERE validated_steps > 0 OR last_synced_at > created_at
           OR (NOT antifraud_flagged AND NOT EXISTS (
               SELECT 1 FROM public.gps_daily_tracks t
               WHERE t.daily_summary_id = daily_step_summaries.id
           ))
        ON CONFLICT (summary_id) DO NOTHING
    """)
    op.execute("""
        CREATE OR REPLACE FUNCTION backend_internal.current_timezone_offset(account_id uuid)
        RETURNS integer LANGUAGE sql STABLE AS $$
            SELECT COALESCE((
                SELECT d.timezone_offset_minutes FROM public.daily_step_summaries d
                JOIN backend_internal.step_sync_days s ON s.summary_id = d.id
                WHERE d.user_id = account_id
                ORDER BY d.last_synced_at DESC, d.activity_date DESC LIMIT 1
            ), 180)
        $$
    """)
    op.execute("""
        CREATE TABLE IF NOT EXISTS backend_internal.streak_days (
            user_id uuid NOT NULL REFERENCES public.users(id) ON DELETE CASCADE,
            activity_date date NOT NULL,
            prior_date date,
            prior_streak integer NOT NULL,
            used_freeze boolean NOT NULL,
            PRIMARY KEY (user_id, activity_date)
        )
    """)


def downgrade() -> None:
    op.execute("DROP FUNCTION backend_internal.current_timezone_offset(uuid)")
    op.execute("""
        DROP TABLE backend_internal.streak_days,
            backend_internal.step_sync_days, backend_internal.order_balances,
            backend_internal.mutation_receipts
    """)
    op.execute("DROP SCHEMA backend_internal")
