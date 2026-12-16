from alembic import op

revision = "0008_ab_assignments"
down_revision = "0007_challenge_reward_points"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.execute("""
        CREATE TABLE backend_internal.ab_assignments (
            user_id uuid PRIMARY KEY REFERENCES public.users(id) ON DELETE CASCADE,
            anon_user_id uuid NOT NULL UNIQUE DEFAULT gen_random_uuid(),
            manual_group text CHECK (manual_group IN ('A', 'B')),
            ab_group text GENERATED ALWAYS AS (
                COALESCE(manual_group, CASE
                    WHEN get_byte(sha256(uuid_send(anon_user_id) || 'ecotrack-ec31-v1'::bytea), 0)
                         < 128 THEN 'A'
                    ELSE 'B'
                END)
            ) STORED NOT NULL
        )
    """)
    op.execute("""
        CREATE FUNCTION backend_internal.assign_ec31_group()
        RETURNS trigger LANGUAGE plpgsql AS $$
        BEGIN
            INSERT INTO backend_internal.ab_assignments (user_id) VALUES (NEW.id);
            RETURN NEW;
        END;
        $$
    """)
    # Install the trigger before the backfill so account writes cannot skip the assignment.
    op.execute("""
        CREATE TRIGGER trg_users_assign_ec31_group
        AFTER INSERT ON public.users
        FOR EACH ROW EXECUTE FUNCTION backend_internal.assign_ec31_group()
    """)
    op.execute("""
        INSERT INTO backend_internal.ab_assignments (user_id)
        SELECT id FROM public.users
    """)


def downgrade() -> None:
    op.execute("DROP TRIGGER trg_users_assign_ec31_group ON public.users")
    op.execute("DROP FUNCTION backend_internal.assign_ec31_group()")
    op.execute("DROP TABLE backend_internal.ab_assignments")
