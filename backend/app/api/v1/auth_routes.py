import asyncio
import re
from contextlib import suppress
from datetime import timedelta

import asyncpg
from fastapi import APIRouter, Request, Response

from app.api.dependencies import (
    AppSettings,
    AuthUser,
    Db,
    MutationKey,
    consent_audit_context,
    database_connection,
)
from app.api.errors import CatalogException, ErrorResponse
from app.api.v1 import API_PREFIX, RATE_LIMIT_RESPONSE
from app.api.v1.auth_models import (
    AuthSessionResponse,
    GoogleFormalPhoneRequest,
    LogoutRequest,
    OAuthExchangeRequest,
    TokenRefreshRequest,
    UserProfileResponse,
)
from app.application.auth_service import refresh_session, sign_in, signing_key, token_hash
from app.infrastructure.db.idempotency import OAuthExchangeReceipt, replay_mutation
from app.infrastructure.db.repositories.user_repo import load_profile, lock_user
from app.infrastructure.oauth.google_provider import exchange_google_code
from app.infrastructure.oauth.vk_provider import exchange_vk_code
from app.infrastructure.oauth.yandex_provider import OAuthIdentity, exchange_yandex_code

router = APIRouter(
    prefix=f"{API_PREFIX}/auth", tags=["Auth & 152-FZ"], responses=RATE_LIMIT_RESPONSE
)


@router.post(
    "/oauth/exchange",
    operation_id="exchangeOAuthCode",
    responses={code: {"model": ErrorResponse} for code in (400, 401, 403, 409, 422, 503)},
)
async def exchange_oauth(
    body: OAuthExchangeRequest,
    key: MutationKey,
    settings: AppSettings,
    request: Request,
) -> AuthSessionResponse:
    if not body.consent_scope.personal_data_152fz:
        raise CatalogException("FZ152_CONSENT_REQUIRED")
    if body.provider == "google" and not settings.academic_lab_allow_google_oauth:
        raise CatalogException("OAUTH_PROVIDER_UNAVAILABLE")
    _validate_oauth_request(body, settings)
    receipt = OAuthExchangeReceipt(
        key, body.model_dump(mode="json", exclude_none=True), signing_key(settings)
    )
    async with database_connection(request.app) as connection:
        cached = await receipt.reserve(connection)
    if cached is not None:
        return cached
    try:
        try:
            async with asyncio.timeout(15):
                identity = await _exchange_oauth(body, settings)
        except TimeoutError as exc:
            raise CatalogException("OAUTH_PROVIDER_UNAVAILABLE") from exc
        peer, agent = consent_audit_context(request)
        async with database_connection(request.app) as connection:
            return await receipt.complete(
                connection,
                lambda: sign_in(connection, settings, body, identity, peer=peer, user_agent=agent),
                timedelta(seconds=settings.jwt_access_token_ttl_seconds),
            )
    except BaseException:
        # If cleanup cannot reach Postgres, the reservation expires automatically.
        with suppress(CatalogException, asyncpg.PostgresError):
            async with database_connection(request.app) as connection:
                await receipt.abandon(connection)
        raise


def _validate_oauth_request(body: OAuthExchangeRequest, settings: AppSettings) -> None:
    redirect = {
        "yandex": settings.yandex_oauth_redirect_uri,
        "vk": settings.vk_oauth_redirect_uri,
        "google": settings.google_oauth_redirect_uri,
    }[body.provider]
    if body.redirect_uri != redirect or not re.fullmatch(
        r"[A-Za-z0-9._~\-]{43,128}", body.code_verifier
    ):
        raise CatalogException("OAUTH_PKCE_VERIFICATION_FAILED")
    if body.provider == "vk" and (body.device_id is None or body.state is None):
        raise CatalogException("OAUTH_PKCE_VERIFICATION_FAILED")


async def _exchange_oauth(body: OAuthExchangeRequest, settings: AppSettings) -> OAuthIdentity:
    if body.provider == "vk":
        if body.device_id is None or body.state is None:
            raise CatalogException("OAUTH_PKCE_VERIFICATION_FAILED")
        return await exchange_vk_code(
            settings,
            body.authorization_code,
            body.code_verifier,
            device_id=body.device_id,
            state=body.state,
        )
    exchange = exchange_yandex_code if body.provider == "yandex" else exchange_google_code
    return await exchange(settings, body.authorization_code, body.code_verifier)


@router.post(
    "/google-phone",
    operation_id="submitGoogleFormalPhone",
    responses={code: {"model": ErrorResponse} for code in (400, 401, 409, 422)},
)
async def google_phone(
    body: GoogleFormalPhoneRequest, key: MutationKey, principal: AuthUser, connection: Db
) -> UserProfileResponse:
    return await replay_mutation(
        connection,
        scope=str(principal.user_id),
        key=key,
        operation="submitGoogleFormalPhone",
        payload=body.model_dump(mode="json"),
        execute=lambda: _save_google_phone(body, principal, connection),
        model=UserProfileResponse,
        user_id=principal.user_id,
        authorize_replay=lambda: _lock_google_phone_account(principal, connection),
    )


async def _lock_google_phone_account(principal: AuthUser, connection: Db) -> None:
    await lock_user(connection, principal.user_id, session_id=principal.session_id)
    if not await connection.fetchval(
        "SELECT is_152fz_consent_active FROM users WHERE id = $1", principal.user_id
    ):
        raise CatalogException("FZ152_CONSENT_REVOKED")


async def _save_google_phone(
    body: GoogleFormalPhoneRequest, principal: AuthUser, connection: Db
) -> UserProfileResponse:
    user_id = principal.user_id
    async with connection.transaction():
        await _lock_google_phone_account(principal, connection)
        await connection.execute(
            """
            UPDATE users
            SET formal_phone_e164 = $2, requires_formal_phone = false, updated_at = now()
            WHERE id = $1 AND requires_formal_phone
            """,
            user_id,
            body.formal_phone_e164,
        )
        return await load_profile(connection, user_id)


@router.post(
    "/refresh", operation_id="refreshAccessToken", responses={401: {"model": ErrorResponse}}
)
async def refresh(
    body: TokenRefreshRequest, settings: AppSettings, connection: Db, request: Request
) -> AuthSessionResponse:
    peer, agent = consent_audit_context(request)
    return await refresh_session(connection, settings, body, peer=peer, user_agent=agent)


@router.post(
    "/logout",
    status_code=204,
    operation_id="logoutSession",
    responses={401: {"model": ErrorResponse}},
)
async def logout(body: LogoutRequest, principal: AuthUser, connection: Db) -> Response:
    async with connection.transaction():
        await lock_user(connection, principal.user_id)
        revoked = await connection.fetchval(
            """
            UPDATE auth_refresh_sessions SET revoked_at = now()
            WHERE id = $1 AND user_id = $2 AND token_hash = $3 AND revoked_at IS NULL
            RETURNING id
            """,
            principal.session_id,
            principal.user_id,
            token_hash(body.refresh_token),
        )
        if revoked is None:
            raise CatalogException("REFRESH_TOKEN_EXPIRED_OR_REVOKED")
    return Response(status_code=204)
