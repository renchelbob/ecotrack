from datetime import UTC, date, datetime, timedelta
from decimal import Decimal
from uuid import UUID

import asyncpg

from app.api.errors import CatalogException
from app.api.v1.activity_models import DailyActivitySummaryResponse, SyncDailyStepsRequest
from app.application.auth_service import AccessSession
from app.domain.hybrid_co2 import automatic_emissions, calculate_step_reward_delta
from app.infrastructure.db.idempotency import claim_in_flight_key, claim_ledger_key, replay_mutation
from app.infrastructure.db.repositories import badge_repo, social_repo, user_repo
from app.infrastructure.db.transactions import lock_cross_user_mutations, retry_deadlock


def assert_activity_access(user: asyncpg.Record, *, from_sensor: bool = False) -> None:
    if user["requires_formal_phone"]:
        raise CatalogException("GOOGLE_FORMAL_PHONE_REQUIRED")
    if not user["is_152fz_consent_active"]:
        raise CatalogException("FZ152_CONSENT_REVOKED")
    if from_sensor and not user["step_scope"]:
        raise CatalogException("FZ152_HEALTH_SENSOR_CONSENT_MISSING")


async def _activity_user(
    connection: asyncpg.Connection, user_id: UUID, session: AccessSession | None
) -> asyncpg.Record:
    # Consent changes take the same user lock. Read the journal after acquiring it.
    session_id = session.principal.session_id if session is not None else None
    await user_repo.lock_user(connection, user_id, session_id=session_id)
    user = await connection.fetchrow(
        """
        SELECT u.*, COALESCE((
            SELECT action <> 'revoked' AND (consent_scope->>'health_steps_sensor')::boolean
            FROM fz152_consent_journal WHERE user_id = u.id
            ORDER BY recorded_at DESC, id DESC LIMIT 1
        ), false) AS step_scope FROM users u WHERE u.id = $1
        """,
        user_id,
    )
    if user is None:
        raise CatalogException("AUTH_TOKEN_INVALID")
    assert_activity_access(user, from_sensor=True)
    return user


async def _read_previous_request(
    connection: asyncpg.Connection, key: UUID, user_id: UUID, activity_date: date
) -> asyncpg.Record | None:
    ledger = await connection.fetchrow(
        """
        SELECT p.user_id, p.operation_type, d.activity_date
        FROM point_ledger p LEFT JOIN daily_step_summaries d ON d.id = p.reference_entity_id
        WHERE p.idempotency_key = $1
        """,
        key,
    )
    if ledger is not None and (
        ledger["user_id"] != user_id
        or ledger["operation_type"] != "daily_steps_reward"
        or ledger["activity_date"] != activity_date
    ):
        raise CatalogException("IDEMPOTENCY_KEY_PAYLOAD_MISMATCH")
    return ledger


async def streak_after_activity(
    connection: asyncpg.Connection,
    user: asyncpg.Record,
    activity_date: date,
    steps: int,
    total_co2: int,
    *,
    local_today: date,
) -> tuple[int, int, date | None]:
    previous = user["last_active_local_date"]
    current = user["current_streak_days"]
    freezes = user["streak_freeze_count"]
    if steps < 1000 and total_co2 < user["daily_co2_goal_grams"]:
        return current, freezes, previous
    gap = (activity_date - previous).days if previous is not None else None
    if gap == -1 and previous == local_today:
        transition = await connection.fetchrow(
            """
            WITH old AS (
                SELECT prior_date, prior_streak, used_freeze FROM backend_internal.streak_days
                WHERE user_id = $1 AND activity_date = $2 AND prior_date IS DISTINCT FROM $3
            )
            UPDATE backend_internal.streak_days t SET used_freeze = false,
                prior_streak = CASE WHEN old.prior_date = $3::date - 1
                                   THEN old.prior_streak + 1 ELSE 1 END,
                prior_date = $3
            FROM old WHERE t.user_id = $1 AND t.activity_date = $2
            RETURNING t.prior_streak, old.used_freeze AS refunded
            """,
            user["id"],
            previous,
            activity_date,
        )
        if transition is not None:
            return (
                max(current, transition["prior_streak"] + 1),
                freezes + transition["refunded"],
                previous,
            )
    if gap is not None and gap <= 0:
        return current, freezes, previous
    use_freeze = gap == 2 and freezes > 0
    await connection.execute(
        """
        INSERT INTO backend_internal.streak_days
            (user_id, activity_date, prior_date, prior_streak, used_freeze)
        VALUES ($1, $2, $3, $4, $5)
        """,
        user["id"],
        activity_date,
        previous,
        current,
        use_freeze,
    )
    return current + 1 if gap == 1 or use_freeze else 1, freezes - use_freeze, activity_date


def to_activity_summary(
    row: asyncpg.Record, *, balance: int, points_delta: int = 0
) -> DailyActivitySummaryResponse:
    fields = {
        name: row[name]
        for name in DailyActivitySummaryResponse.model_fields
        if name not in {"points_balance", "points_delta_applied"}
    }
    return DailyActivitySummaryResponse.model_validate(
        fields | {"points_balance": balance, "points_delta_applied": points_delta}
    )


@retry_deadlock
async def sync_steps(
    connection: asyncpg.Connection,
    user_id: UUID,
    key: UUID,
    body: SyncDailyStepsRequest,
    *,
    session: AccessSession | None = None,
) -> DailyActivitySummaryResponse:
    now = datetime.now(UTC)
    if body.activity_date > (now + timedelta(minutes=body.timezone_offset_minutes)).date():
        raise CatalogException("ACTIVITY_DATE_IN_FUTURE")
    if body.raw_sensor_steps > 100_000:
        async with connection.transaction():
            await claim_in_flight_key(connection, str(user_id), key)
            user = await _activity_user(connection, user_id, session)
            if await connection.fetchval(
                "SELECT 1 FROM backend_internal.mutation_receipts WHERE scope = $1 AND key = $2 "
                "AND (expires_at IS NULL OR expires_at > clock_timestamp())",
                str(user_id),
                key,
            ):
                raise CatalogException("IDEMPOTENCY_KEY_PAYLOAD_MISMATCH")
            await _record_step_cap_rejection(connection, user, body)
        raise CatalogException("ANTIFRAUD_DAILY_STEP_CAP_EXCEEDED")

    async def apply_steps() -> DailyActivitySummaryResponse:
        await claim_ledger_key(connection, key)
        await lock_cross_user_mutations(connection)
        user = await _activity_user(connection, user_id, session)
        replay = await _read_previous_request(connection, key, user_id, body.activity_date)
        current = await connection.fetchrow(
            """
            SELECT d.*, synced.summary_id IS NOT NULL AS sensor_synced
            FROM daily_step_summaries d LEFT JOIN backend_internal.step_sync_days synced
                ON synced.summary_id = d.id
            WHERE d.user_id = $1 AND d.activity_date = $2
            """,
            user_id,
            body.activity_date,
        )
        if replay is not None and current is not None:
            if (
                current["raw_sensor_steps"] != body.raw_sensor_steps
                or current["timezone_offset_minutes"] != body.timezone_offset_minutes
                or (
                    body.stride_length_cm is not None
                    and current["stride_length_cm"] != body.stride_length_cm
                )
            ):
                raise CatalogException("IDEMPOTENCY_KEY_PAYLOAD_MISMATCH")
            return to_activity_summary(current, balance=user["points_balance"])
        return await _save_steps(connection, user, current, key, body, datetime.now(UTC))

    return await replay_mutation(
        connection,
        scope=str(user_id),
        key=key,
        operation="syncDailyStepsSummary",
        payload=body.model_dump(mode="json"),
        execute=apply_steps,
        model=DailyActivitySummaryResponse,
        user_id=user_id,
        fail_if_busy=True,
        authorize_replay=lambda: _activity_user(connection, user_id, session),
    )


async def _record_step_cap_rejection(
    connection: asyncpg.Connection, user: asyncpg.Record, body: SyncDailyStepsRequest
) -> None:
    await connection.execute(
        """
        INSERT INTO daily_step_summaries (
            user_id, activity_date, timezone_offset_minutes, stride_length_cm,
            antifraud_flagged, antifraud_reason
        ) VALUES ($1, $2, $3, $4, true, 'DAILY_CAP_100K_EXCEEDED')
        ON CONFLICT (user_id, activity_date) DO UPDATE
        SET antifraud_flagged = true, antifraud_reason = EXCLUDED.antifraud_reason
        """,
        user["id"],
        body.activity_date,
        body.timezone_offset_minutes,
        body.stride_length_cm or user["stride_length_cm"],
    )


async def _save_steps(
    connection: asyncpg.Connection,
    user: asyncpg.Record,
    current: asyncpg.Record | None,
    key: UUID,
    body: SyncDailyStepsRequest,
    now: datetime,
) -> DailyActivitySummaryResponse:
    previous_steps = current["validated_steps"] if current else 0
    previous_points = current["points_awarded_for_day"] if current else 0
    allocated_distance = current["allocated_gps_distance_m"] if current else Decimal(0)
    allocated_grams = current["allocated_co2_saved_grams"] if current else 0
    previous_co2 = current["total_co2_saved_grams"] if current else 0
    step_increase = body.raw_sensor_steps - previous_steps
    sensor_synced = current is not None and current["sensor_synced"]
    if current is not None and sensor_synced:
        lag = now - current["last_synced_at"]
        elapsed = Decimal(lag.days * 86_400 + lag.seconds) + Decimal(lag.microseconds).scaleb(-6)
        if elapsed >= 30 and step_increase > 500 and step_increase > Decimal("4.5") * elapsed:
            raise CatalogException("ANTIFRAUD_STEP_SPIKE_DETECTED")
    validated = max(previous_steps, body.raw_sensor_steps)
    stride = body.stride_length_cm or (current["stride_length_cm"] if current else None)
    stride = stride or user["stride_length_cm"]
    if current and sensor_synced and body.raw_sensor_steps <= previous_steps:
        # A stale snapshot must not overwrite the stride or timestamp of a newer one.
        return to_activity_summary(current, balance=user["points_balance"])
    estimate = max(Decimal(0), Decimal(validated * stride).scaleb(-2) - allocated_distance)
    auto_grams = automatic_emissions(estimate)
    total = allocated_grams + auto_grams
    reward = calculate_step_reward_delta(validated, previous_points)
    points_awarded = previous_points + reward
    co2_delta = total - previous_co2
    # The query is a SQL literal and all eight values are bound parameters.
    # nosemgrep: python.lang.security.audit.sqli.asyncpg-sqli.asyncpg-sqli
    summary = await connection.fetchrow(
        """
        INSERT INTO daily_step_summaries (
            user_id, activity_date, timezone_offset_minutes, raw_sensor_steps,
            validated_steps, stride_length_cm, auto_default_co2_saved_grams, points_awarded_for_day
        ) VALUES ($1, $2, $3, $4, $5, $6, $7, $8)
        ON CONFLICT (user_id, activity_date) DO UPDATE SET
            raw_sensor_steps = EXCLUDED.raw_sensor_steps,
            validated_steps = EXCLUDED.validated_steps,
            stride_length_cm = EXCLUDED.stride_length_cm,
            timezone_offset_minutes = EXCLUDED.timezone_offset_minutes,
            auto_default_co2_saved_grams = EXCLUDED.auto_default_co2_saved_grams,
            points_awarded_for_day = EXCLUDED.points_awarded_for_day,
            last_synced_at = clock_timestamp()
        RETURNING *
        """,
        user["id"],
        body.activity_date,
        body.timezone_offset_minutes,
        body.raw_sensor_steps,
        validated,
        stride,
        auto_grams,
        points_awarded,
    )
    assert summary is not None  # noqa: S101 — INSERT ... RETURNING always returns one row.
    await connection.execute(
        """
        INSERT INTO backend_internal.step_sync_days (summary_id) VALUES ($1) ON CONFLICT DO NOTHING
        """,
        summary["id"],
    )
    if reward:
        await connection.execute(
            """
            INSERT INTO point_ledger (
                user_id, idempotency_key, operation_type, points_delta, co2_delta_grams,
                reference_entity_type, reference_entity_id, description
            ) VALUES ($1, $2, 'daily_steps_reward', $3, $4, 'daily_step_summaries', $5, 'Шаги')
            """,
            user["id"],
            key,
            reward,
            co2_delta,
            summary["id"],
        )
    streak, freezes, active_date = await streak_after_activity(
        connection,
        user,
        body.activity_date,
        validated,
        total,
        local_today=(now + timedelta(minutes=body.timezone_offset_minutes)).date(),
    )
    await connection.execute(
        """
        UPDATE users SET
            lifetime_co2_saved_grams = GREATEST(0, lifetime_co2_saved_grams + $2::bigint),
            current_streak_days = $3, longest_streak_days = GREATEST(longest_streak_days, $3),
            streak_freeze_count = $4, last_active_local_date = $5, updated_at = now()
        WHERE id = $1
        """,
        user["id"],
        0 if reward else co2_delta,
        streak,
        freezes,
        active_date,
    )
    await social_repo.update_forest(
        connection,
        user["id"],
        body.activity_date,
        grams=co2_delta,
        steps=validated - previous_steps,
    )
    await badge_repo.award_badges(connection, user["id"])
    balance = await user_repo.load_points_balance(connection, user["id"])
    return to_activity_summary(summary, balance=balance, points_delta=reward)
