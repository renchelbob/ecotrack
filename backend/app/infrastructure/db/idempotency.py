import hmac
import json
from collections.abc import Awaitable, Callable
from datetime import timedelta
from hashlib import sha256
from typing import cast
from uuid import UUID, uuid4

import asyncpg
from pydantic import BaseModel

from app.api.errors import CatalogException
from app.api.v1.auth_models import AuthSessionResponse
from app.infrastructure.db.transactions import retry_deadlock

RECEIPT_TTL = timedelta(days=7)
OAUTH_RESERVATION_TTL = timedelta(minutes=1)
_SELECT_RECEIPT = """
SELECT operation, payload_hash, response, user_id, expires_at <= clock_timestamp() AS expired
FROM backend_internal.mutation_receipts WHERE scope = $1 AND key = $2
"""
_DELETE_RECEIPT = "DELETE FROM backend_internal.mutation_receipts WHERE scope = $1 AND key = $2"


def _payload_hash(payload: object, secret: str | None = None) -> bytes:
    packed = json.dumps(payload, sort_keys=True, separators=(",", ":")).encode()
    return hmac.digest(secret.encode(), packed, "sha256") if secret else sha256(packed).digest()


def _check_payload(row: asyncpg.Record, operation: str, digest: bytes) -> None:
    if row["operation"] != operation or not hmac.compare_digest(row["payload_hash"], digest):
        raise CatalogException("IDEMPOTENCY_KEY_PAYLOAD_MISMATCH")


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
    authorize_replay: Callable[[], Awaitable[object]] | None = None,
    encryption_key: str | None = None,
    fail_if_busy: bool = False,
) -> T:
    digest = _payload_hash(payload, encryption_key)
    async with connection.transaction():
        if fail_if_busy:
            await claim_in_flight_key(connection, scope, key)
        else:
            await wait_for_in_flight_key(connection, scope, key)
        row = await connection.fetchrow(_SELECT_RECEIPT, scope, key)
        if row is not None:
            if row["expired"]:
                await connection.execute(_DELETE_RECEIPT, scope, key)
            else:
                if authorize_replay is not None:
                    await authorize_replay()
                _check_payload(row, operation, digest)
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
            VALUES ($1, $2, $3, $4, $5, $6, clock_timestamp() + $7::interval)
            """,
            scope,
            key,
            operation,
            digest,
            data,
            user_id,
            RECEIPT_TTL,
        )
        return result


class OAuthExchangeReceipt:
    # An unowned row holds a short lease and a random token identifying its worker.
    # Account creation, session creation and the completed receipt commit together.
    def __init__(self, key: UUID, payload: object, secret: str) -> None:
        self.key = key
        self.digest = _payload_hash(payload, secret)
        self.secret = secret
        self.reservation = uuid4().bytes

    @retry_deadlock
    async def reserve(self, connection: asyncpg.Connection) -> AuthSessionResponse | None:
        async with connection.transaction():
            await claim_in_flight_key(connection, "oauth", self.key)
            row = await connection.fetchrow(_SELECT_RECEIPT, "oauth", self.key)
            if row is not None:
                if not row["expired"]:
                    _check_payload(row, "exchangeOAuthCode", self.digest)
                    if row["user_id"] is None:
                        raise CatalogException("IDEMPOTENCY_IN_FLIGHT")
                    data: bytes = await connection.fetchval(
                        "SELECT pgp_sym_decrypt_bytea($1, $2)", row["response"], self.secret
                    )
                    return AuthSessionResponse.model_validate_json(data)
                if row["user_id"] is not None:
                    raise CatalogException("OAUTH_CODE_EXCHANGE_FAILED")
                await connection.execute(_DELETE_RECEIPT, "oauth", self.key)
            await connection.execute(
                """
                INSERT INTO backend_internal.mutation_receipts
                    (scope, key, operation, payload_hash, response, expires_at)
                VALUES ('oauth', $1, 'exchangeOAuthCode', $2, $3, clock_timestamp() + $4::interval)
                """,
                self.key,
                self.digest,
                self.reservation,
                OAUTH_RESERVATION_TTL,
            )
        return None

    @retry_deadlock
    async def complete(
        self,
        connection: asyncpg.Connection,
        execute: Callable[[], Awaitable[AuthSessionResponse]],
        ttl: timedelta,
    ) -> AuthSessionResponse:
        async with connection.transaction():
            await wait_for_in_flight_key(connection, "oauth", self.key)
            row = await connection.fetchrow(
                """
                SELECT key FROM backend_internal.mutation_receipts
                WHERE scope = 'oauth' AND key = $1 AND user_id IS NULL AND response = $2
                FOR UPDATE
                """,
                self.key,
                self.reservation,
            )
            if row is None:
                raise CatalogException("OAUTH_PROVIDER_UNAVAILABLE")
            result = await execute()
            await connection.execute(
                """
                UPDATE backend_internal.mutation_receipts SET user_id = $2,
                    response = pgp_sym_encrypt_bytea($3, $4),
                    expires_at = transaction_timestamp() + $5::interval
                WHERE scope = 'oauth' AND key = $1
                """,
                self.key,
                result.user.id,
                result.model_dump_json().encode(),
                self.secret,
                ttl,
            )
            return result

    async def abandon(self, connection: asyncpg.Connection) -> None:
        await connection.execute(
            """
            DELETE FROM backend_internal.mutation_receipts
            WHERE scope = 'oauth' AND key = $1 AND user_id IS NULL AND response = $2
            """,
            self.key,
            self.reservation,
        )


async def purge_expired_receipts(connection: asyncpg.Connection, limit: int) -> int:
    deleted: int = await connection.fetchval(
        """
        WITH expired AS (
            SELECT scope, key FROM backend_internal.mutation_receipts
            WHERE expires_at <= statement_timestamp()
            ORDER BY expires_at LIMIT $1 FOR UPDATE SKIP LOCKED
        ), deleted AS (
            DELETE FROM backend_internal.mutation_receipts r
            USING expired e WHERE r.scope = e.scope AND r.key = e.key
            RETURNING 1
        )
        SELECT count(*) FROM deleted
        """,
        limit,
    )
    return deleted


async def _claim_in_flight_lock(connection: asyncpg.Connection, lock_key: str) -> None:
    if not await connection.fetchval(
        "SELECT pg_try_advisory_xact_lock(hashtextextended($1, 1))", lock_key
    ):
        raise CatalogException("IDEMPOTENCY_IN_FLIGHT")


async def claim_in_flight_key(connection: asyncpg.Connection, scope: str, key: UUID) -> None:
    await _claim_in_flight_lock(connection, f"{scope}:{key}")


async def wait_for_in_flight_key(connection: asyncpg.Connection, scope: str, key: UUID) -> None:
    # Some operations support natural retries but have no declared in-flight 409 response.
    await connection.execute(
        "SELECT pg_advisory_xact_lock(hashtextextended($1, 1))", f"{scope}:{key}"
    )


async def claim_ledger_key(connection: asyncpg.Connection, key: UUID) -> None:
    # Orders, step rewards and point reports share the globally unique ledger key.
    await _claim_in_flight_lock(connection, str(key))
