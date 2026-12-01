import hmac
import json
from collections.abc import Awaitable, Callable
from datetime import datetime
from hashlib import sha256
from typing import cast
from uuid import UUID

import asyncpg
from pydantic import BaseModel

from app.api.errors import CatalogException
from app.infrastructure.db.transactions import retry_deadlock


@retry_deadlock
async def replay_mutation[T: BaseModel | None](
    connection: asyncpg.Connection,
    *,
    scope: str,
    key: UUID,
    operation: str,
    payload: object,
    execute: Callable[[], Awaitable[T]],
    model: type[BaseModel] | None,
    user_id: UUID | None = None,
    response_owner: Callable[[T], UUID] | None = None,
    authorize_replay: Callable[[], Awaitable[object]] | None = None,
    encryption_key: str | None = None,
    expires_at: datetime | None = None,
    fail_if_busy: bool = False,
) -> T:
    packed = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode()
    digest = (
        hmac.digest(encryption_key.encode(), packed, "sha256")
        if encryption_key is not None
        else sha256(packed).digest()
    )
    async with connection.transaction():
        if fail_if_busy:
            await claim_in_flight_key(connection, key)
        else:
            await wait_for_in_flight_key(connection, key)
        row = await connection.fetchrow(
            """
            SELECT operation, payload_hash, response, expires_at <= now() AS expired
            FROM backend_internal.mutation_receipts WHERE scope = $1 AND key = $2
            """,
            scope,
            key,
        )
        if row is not None:
            if authorize_replay is not None:
                await authorize_replay()
            if row["operation"] != operation or not hmac.compare_digest(
                row["payload_hash"], digest
            ):
                raise CatalogException("IDEMPOTENCY_KEY_PAYLOAD_MISMATCH")
            if row["expired"]:
                raise CatalogException("OAUTH_CODE_EXCHANGE_FAILED")
            if model is None:
                return cast(T, None)
            data: bytes = row["response"]
            if encryption_key is not None:
                data = await connection.fetchval(
                    "SELECT pgp_sym_decrypt_bytea($1, $2)", data, encryption_key
                )
            return cast(T, model.model_validate_json(data))

        result = await execute()
        data = result.model_dump_json().encode() if result is not None else b""
        if encryption_key is not None:
            data = await connection.fetchval(
                "SELECT pgp_sym_encrypt_bytea($1, $2)", data, encryption_key
            )
        await connection.execute(
            """
            INSERT INTO backend_internal.mutation_receipts
                (scope, key, operation, payload_hash, response, user_id, expires_at)
            VALUES ($1, $2, $3, $4, $5, $6, $7)
            """,
            scope,
            key,
            operation,
            digest,
            data,
            response_owner(result) if response_owner is not None else user_id,
            expires_at,
        )
        return result


async def claim_in_flight_key(connection: asyncpg.Connection, key: UUID) -> None:
    # The established ledger/order lock namespace is global because keys are unique
    # in those tables. The surrounding transaction releases the lock on exit.
    if not await connection.fetchval(
        "SELECT pg_try_advisory_xact_lock(hashtextextended($1, 1))", str(key)
    ):
        raise CatalogException("IDEMPOTENCY_IN_FLIGHT")


async def wait_for_in_flight_key(connection: asyncpg.Connection, key: UUID) -> None:
    # Some operations support natural retries but have no declared in-flight 409 response.
    await connection.execute("SELECT pg_advisory_xact_lock(hashtextextended($1, 1))", str(key))
