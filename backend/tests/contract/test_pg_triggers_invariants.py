import asyncio
import os
from uuid import uuid4, uuid7

import asyncpg
import pytest

from app.api.errors import CatalogException
from app.infrastructure.db.idempotency import (
    claim_in_flight_key,
    claim_ledger_key,
    wait_for_in_flight_key,
)

pytestmark = pytest.mark.skipif("TEST_DATABASE_URL" not in os.environ, reason="requires PostGIS")


@pytest.mark.asyncio
async def test_receipt_lock_contention_is_limited_to_the_same_scope() -> None:
    dsn = os.environ["TEST_DATABASE_URL"]
    first = await asyncpg.connect(dsn)
    try:
        second = await asyncpg.connect(dsn)
        try:
            scope, other_scope = str(uuid4()), str(uuid4())
            key = uuid7()
            async with first.transaction(), second.transaction():
                await wait_for_in_flight_key(first, scope, key)
                with pytest.raises(CatalogException, match="IDEMPOTENCY_IN_FLIGHT"):
                    await claim_in_flight_key(second, scope, key)
                async with asyncio.timeout(3):
                    await wait_for_in_flight_key(second, other_scope, key)
                with pytest.raises(CatalogException, match="IDEMPOTENCY_IN_FLIGHT"):
                    await claim_in_flight_key(first, other_scope, key)
                await claim_ledger_key(second, key)
                with pytest.raises(CatalogException, match="IDEMPOTENCY_IN_FLIGHT"):
                    await claim_ledger_key(first, key)
        finally:
            await second.close()
    finally:
        await first.close()


@pytest.mark.asyncio
async def test_ledger_rejects_mutation_and_rolls_back_overdraft() -> None:
    connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
    tx = connection.transaction()
    await tx.start()
    try:
        suffix = uuid4().hex.upper()
        user = await connection.fetchval(
            "INSERT INTO users (display_name, friend_code) VALUES ('Test', $1) RETURNING id",
            f"ECO-{suffix[:4]}-{suffix[4:8]}",
        )
        ledger = await connection.fetchval(
            """
            INSERT INTO point_ledger (user_id, idempotency_key, operation_type, points_delta,
                                      description)
            VALUES ($1, $2, 'admin_adjustment', 25, 'Test') RETURNING id
            """,
            user,
            uuid7(),
        )
        with pytest.raises(asyncpg.IntegrityConstraintViolationError):
            async with connection.transaction():
                await connection.execute(
                    "UPDATE point_ledger SET points_delta = 26 WHERE id = $1", ledger
                )
        with pytest.raises(asyncpg.IntegrityConstraintViolationError):
            async with connection.transaction():
                await connection.execute("DELETE FROM point_ledger WHERE id = $1", ledger)
        with pytest.raises(asyncpg.CheckViolationError):
            async with connection.transaction():
                await connection.execute(
                    """
                    INSERT INTO point_ledger (user_id, idempotency_key, operation_type,
                                              points_delta, description)
                    VALUES ($1, $2, 'shop_purchase', -26, 'Test overdraft')
                    """,
                    user,
                    uuid7(),
                )
        assert (
            await connection.fetchval("SELECT points_balance FROM users WHERE id = $1", user) == 25
        )
        assert (
            await connection.fetchval("SELECT count(*) FROM point_ledger WHERE user_id = $1", user)
            == 1
        )
    finally:
        await tx.rollback()
        await connection.close()
