import asyncio
import os
import re
import time
from collections.abc import Iterator
from concurrent.futures import ThreadPoolExecutor
from datetime import UTC, datetime, timedelta, timezone
from hashlib import sha256
from pathlib import Path
from threading import Event
from urllib.parse import parse_qs
from uuid import UUID, uuid4, uuid7

import asyncpg
import httpx
import pytest
import schemathesis
from fastapi.testclient import TestClient
from pydantic import SecretStr
from starlette.routing import compile_path

from app.api import dependencies
from app.api.v1 import auth_routes
from app.api.v1.ledger_shop_models import CartLineInput
from app.api.v1.map_rso_models import WastePointsBboxResponse
from app.api.errors import CatalogException
from app.api.v1.activity_models import SyncDailyStepsRequest
from app.api.v1.auth_models import UserProfileResponse
from app.application.activity_service import sync_steps
from app.application.auth_service import AccessSession, Principal
from app.application.ledger_shop_service import checkout
from app.config import Settings
from app.infrastructure.db.idempotency import purge_expired_receipts, replay_mutation
from app.infrastructure.db.pool import configure_connection
from app.infrastructure.db.repositories.user_repo import load_profile, lock_user
from app.infrastructure.oauth import vk_provider
from app.infrastructure.oauth.yandex_provider import OAuthIdentity
from app.main import app

pytestmark = pytest.mark.skipif("TEST_DATABASE_URL" not in os.environ, reason="requires PostGIS")

FINGERPRINT = "test-installation-001"
MOSCOW_OFFSET = timezone(timedelta(hours=3))


@pytest.fixture(scope="module")
def validate_contract_response():
    contract_path = Path(__file__).resolve().parents[3] / "contracts" / "openapi.yaml"
    schema = schemathesis.openapi.from_path(contract_path)
    paths = [
        (compile_path(path)[0], path, methods)
        for path, methods in schema.raw_schema["paths"].items()
    ]

    def validate(response: httpx.Response) -> None:
        request = response.request
        method = request.method.lower()
        for pattern, path, methods in paths:
            if method in methods and pattern.fullmatch(request.url.path):
                operation = schema[path][method]
                if (
                    response.is_success
                    or str(response.status_code) in operation.definition.raw["responses"]
                ):
                    response.read()
                    operation.validate_response(response)
                return
        pytest.fail(f"Operation missing from OpenAPI: {request.method} {request.url.path}")

    return validate


@pytest.fixture
def vk_subject() -> int:
    return uuid4().int % 10**15 + 1


@pytest.fixture
def oauth_client(
    monkeypatch: pytest.MonkeyPatch,
    validate_contract_response,
    request: pytest.FixtureRequest,
    vk_subject: int,
) -> Iterator[TestClient]:
    dsn = os.environ["TEST_DATABASE_URL"]
    subject = f"test-yandex-{uuid4()}"
    monkeypatch.setenv("DATABASE_URL", dsn)
    monkeypatch.setenv("JWT_SECRET_KEY", uuid4().hex + uuid4().hex)
    monkeypatch.setenv("FZ152_DELETION_HMAC_SECRET", uuid4().hex + uuid4().hex)
    monkeypatch.setenv("PUSH_PROVIDER_BACKEND", "noop")
    monkeypatch.setenv("VK_OAUTH_CLIENT_ID", "123456")
    if getattr(request, "param", None) == 1:
        monkeypatch.setenv("DB_POOL_MIN_SIZE", "0")
        monkeypatch.setenv("DB_POOL_MAX_SIZE", "1")

    async def exchange(_settings: Settings, code: str, _verifier: str) -> OAuthIdentity:
        identity = f"{subject}-second" if code == "second-provider-code" else subject
        return OAuthIdentity(identity, "Test EcoTrack", None, None)

    monkeypatch.setattr(auth_routes, "exchange_yandex_code", exchange)
    monkeypatch.setattr(auth_routes, "exchange_google_code", exchange)
    try:
        with TestClient(app) as client:
            client.event_hooks["response"].append(validate_contract_response)
            yield client
    finally:

        async def clean_up() -> None:
            connection = await asyncpg.connect(dsn)
            try:
                async with connection.transaction():
                    await connection.execute("SET LOCAL ecotrack.in_152fz_account_erasure = 'true'")
                    deleted = await connection.fetch(
                        """
                        DELETE FROM users WHERE id IN (
                            SELECT user_id FROM user_oauth_identities
                            WHERE provider_subject_id IN ($1, $2, $3)
                        )
                        RETURNING ARRAY(SELECT challenge_id FROM shared_forest_contributions
                                        WHERE user_id = users.id) AS challenge_ids
                        """,
                        subject,
                        f"{subject}-second",
                        str(vk_subject),
                    )
                    weeks = {week for row in deleted for week in row["challenge_ids"]}
                    if weeks:
                        await connection.execute(
                            """
                            UPDATE shared_forest_challenges c
                            SET current_co2_saved_grams = COALESCE((
                                SELECT sum(p.contributed_co2_grams)
                                FROM shared_forest_contributions p WHERE p.challenge_id = c.id
                            ), 0)
                            WHERE id = ANY($1::uuid[])
                            """,
                            list(weeks),
                        )
            finally:
                await connection.close()

        asyncio.run(clean_up())


def oauth_request(
    client: TestClient,
    code: str = "provider-code",
    provider: str = "yandex",
    *,
    key: str | None = None,
    **provider_fields: str | None,
) -> httpx.Response:
    return client.post(
        "/api/v1/auth/oauth/exchange",
        headers={"Idempotency-Key": key or str(uuid7())},
        json={
            "provider": provider,
            "authorization_code": code,
            "code_verifier": "x" * 43,
            "redirect_uri": "ecotrack://auth/callback",
            "device_fingerprint": FINGERPRINT,
            "policy_version": "1.0.0-2026",
            "consent_scope": {
                "personal_data_152fz": True,
                "health_steps_sensor": True,
                "background_geolocation": False,
            },
            **provider_fields,
        },
    )


def exchange(
    client: TestClient,
    code: str = "provider-code",
    provider: str = "yandex",
    *,
    key: str | None = None,
) -> dict[str, object]:
    response = oauth_request(client, code, provider, key=key)
    assert response.status_code == 200, response.text
    return response.json()


def test_oauth_exchange_replays_without_redeeming_code(
    oauth_client: TestClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    key = str(uuid7())
    response = exchange(oauth_client, key=key)

    async def redeemed(_settings: Settings, _code: str, _verifier: str) -> OAuthIdentity:
        pytest.fail("The original exchange already redeemed the authorization code")

    monkeypatch.setattr(auth_routes, "exchange_yandex_code", redeemed)
    assert exchange(oauth_client, key=key) == response


def test_oauth_registration_grants_welcome_bonus_once(oauth_client: TestClient) -> None:
    first = exchange(oauth_client)
    user = first["user"]
    assert isinstance(user, dict)
    assert user["points_balance"] == 100
    assert user["lifetime_points_earned"] == 100
    bearer = {"Authorization": f"Bearer {first['access_token']}"}
    ledger = oauth_client.get(LEDGER_URL, headers=bearer).json()
    assert (ledger["points_balance"], ledger["lifetime_points_earned"], ledger["total_count"]) == (
        100,
        100,
        1,
    )
    (bonus,) = ledger["items"]
    assert bonus["points_delta"] == 100
    assert bonus["description"] == "Приветственный бонус за регистрацию"
    again = exchange(oauth_client)
    again_user = again["user"]
    assert isinstance(again_user, dict)
    assert again_user["points_balance"] == 100
    assert oauth_client.get(LEDGER_URL, headers=bearer).json()["total_count"] == 1


@pytest.mark.parametrize("oauth_client", [1], indirect=True)
def test_oauth_provider_wait_does_not_hold_database_connection(
    oauth_client: TestClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    key = str(uuid7())
    started, release = Event(), Event()
    exchange_code = auth_routes.exchange_yandex_code

    async def slow_exchange(settings: Settings, code: str, verifier: str) -> OAuthIdentity:
        started.set()
        assert await asyncio.to_thread(release.wait, 10)
        return await exchange_code(settings, code, verifier)

    monkeypatch.setattr(auth_routes, "exchange_yandex_code", slow_exchange)
    with ThreadPoolExecutor(max_workers=1) as executor:
        call = executor.submit(oauth_request, oauth_client, key=key)
        try:
            assert started.wait(5)
            assert oauth_client.get("/readyz").status_code == 200
            duplicate = oauth_request(oauth_client, key=key)
            assert duplicate.status_code == 409
            assert duplicate.json()["error_code"] == "IDEMPOTENCY_IN_FLIGHT"
        finally:
            release.set()
        assert call.result(timeout=5).status_code == 200


def test_oauth_database_retry_does_not_redeem_code_again(
    oauth_client: TestClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    exchange_code = auth_routes.exchange_yandex_code
    sign_in = auth_routes.sign_in
    exchanges = sign_ins = 0

    async def count_exchange(settings: Settings, code: str, verifier: str) -> OAuthIdentity:
        nonlocal exchanges
        exchanges += 1
        return await exchange_code(settings, code, verifier)

    async def sign_in_after_retry(connection: asyncpg.Connection, *args, **kwargs):
        nonlocal sign_ins
        sign_ins += 1
        if sign_ins == 1:
            await connection.execute("DO $$ BEGIN RAISE deadlock_detected; END $$")
        return await sign_in(connection, *args, **kwargs)

    monkeypatch.setattr(auth_routes, "exchange_yandex_code", count_exchange)
    monkeypatch.setattr(auth_routes, "sign_in", sign_in_after_retry)
    key = str(uuid7())
    response = exchange(oauth_client, key=key)
    assert exchange(oauth_client, key=key) == response
    assert (exchanges, sign_ins) == (1, 2)


@pytest.mark.parametrize(
    "token_payload", [{"access_token": "vk-token", "state": "vk-state"}, None, [], 42]
)
def test_vk_exchange_through_http(
    oauth_client: TestClient,
    monkeypatch: pytest.MonkeyPatch,
    vk_subject: int,
    token_payload: object,
) -> None:
    calls: list[str] = []

    def vk_response(request: httpx.Request) -> httpx.Response:
        assert request.method == "POST"
        calls.append(request.url.path)
        if request.url.path == "/oauth2/auth":
            assert not request.url.query
            assert parse_qs(request.content.decode()) == {
                "grant_type": ["authorization_code"],
                "client_id": ["123456"],
                "redirect_uri": ["ecotrack://auth/callback"],
                "code": ["provider-code"],
                "code_verifier": ["x" * 43],
                "device_id": ["vk-device"],
                "state": ["vk-state"],
            }
            return (
                httpx.Response(200, json=token_payload)
                if token_payload is not None
                else (httpx.Response(200, content=b"null"))
            )
        assert request.url.params["client_id"] == "123456"
        assert parse_qs(request.content.decode()) == {"access_token": ["vk-token"]}
        return httpx.Response(200, json={"user": {"user_id": vk_subject, "first_name": "VK User"}})

    async_client = httpx.AsyncClient
    monkeypatch.setattr(
        vk_provider.httpx,
        "AsyncClient",
        lambda **kwargs: async_client(transport=httpx.MockTransport(vk_response), **kwargs),
    )
    key = str(uuid7())
    fields = {"device_id": "vk-device", "state": "vk-state"}
    response = oauth_request(oauth_client, provider="vk", key=key, **fields)
    if not isinstance(token_payload, dict):
        assert response.status_code == 503
        assert response.json()["error_code"] == "OAUTH_PROVIDER_UNAVAILABLE"
        assert calls == ["/oauth2/auth"]
        return
    assert response.status_code == 200, response.text
    assert response.json()["user"]["display_name"] == "VK User"
    assert oauth_request(oauth_client, provider="vk", key=key, **fields).json() == response.json()
    assert calls == ["/oauth2/auth", "/oauth2/user_info"]


def test_vk_exchange_rejects_explicit_null_callback_state(oauth_client: TestClient) -> None:
    response = oauth_request(oauth_client, provider="vk", device_id="vk-device", state=None)
    assert response.status_code == 422
    assert response.json()["error_code"] == "VALIDATION_ERROR"
    assert response.json()["details"][0]["field"] == "body.state"


def test_profile_replay_preserves_a_newer_change(oauth_client: TestClient) -> None:
    session = exchange(oauth_client)
    bearer = {"Authorization": f"Bearer {session['access_token']}"}
    headers = {**bearer, "Idempotency-Key": str(uuid7())}
    path = "/api/v1/users/me"
    first = oauth_client.patch(path, headers=headers, json={"display_name": "First name"})
    assert first.status_code == 200
    newest = oauth_client.patch(
        path, headers={**bearer, "Idempotency-Key": str(uuid7())}, json={"display_name": "New name"}
    )
    assert newest.status_code == 200
    replay = oauth_client.patch(path, headers=headers, json={"display_name": "First name"})
    assert replay.json() == first.json()
    assert oauth_client.get(path, headers=bearer).json()["display_name"] == "New name"
    mismatch = oauth_client.patch(path, headers=headers, json={"display_name": "New name"})
    assert mismatch.status_code == 409
    assert mismatch.json()["error_code"] == "IDEMPOTENCY_KEY_PAYLOAD_MISMATCH"


@pytest.mark.parametrize("purge", [False, True])
def test_profile_receipt_expires_and_is_purged(oauth_client: TestClient, purge: bool) -> None:
    session = exchange(oauth_client)
    key = uuid7()
    headers = {"Authorization": f"Bearer {session['access_token']}", "Idempotency-Key": str(key)}
    path = "/api/v1/users/me"
    response = oauth_client.patch(path, headers=headers, json={"display_name": "First name"})
    assert response.status_code == 200

    async def expire_receipt() -> None:
        connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
        try:
            scope = str(response.json()["id"])
            expires_at = await connection.fetchval(
                "SELECT expires_at FROM backend_internal.mutation_receipts "
                "WHERE scope = $1 AND key = $2",
                scope,
                key,
            )
            assert timedelta(days=6) < expires_at - datetime.now(UTC) <= timedelta(days=7)
            await connection.execute(
                "UPDATE backend_internal.mutation_receipts SET expires_at = now() - interval '1s' "
                "WHERE scope = $1 AND key = $2",
                scope,
                key,
            )
            if purge:
                assert await purge_expired_receipts(connection, 1000) >= 1
                assert not await connection.fetchval(
                    "SELECT 1 FROM backend_internal.mutation_receipts "
                    "WHERE scope = $1 AND key = $2",
                    scope,
                    key,
                )
        finally:
            await connection.close()

    asyncio.run(expire_receipt())
    changed = oauth_client.patch(path, headers=headers, json={"display_name": "New name"})
    assert changed.status_code == 200
    assert changed.json()["display_name"] == "New name"


def test_expired_receipt_does_not_authorize_replay_before_execution(
    oauth_client: TestClient,
) -> None:
    session = exchange(oauth_client)
    user_id = UUID(session["user"]["id"])
    key = uuid7()
    headers = {"Authorization": f"Bearer {session['access_token']}", "Idempotency-Key": str(key)}
    payload = {"display_name": "Receipt test"}
    assert oauth_client.patch("/api/v1/users/me", headers=headers, json=payload).status_code == 200

    async def check() -> None:
        connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
        await configure_connection(connection)

        async def authorize() -> None:
            pytest.fail("Expired receipts must use the execution path's lock order")

        try:
            async with connection.transaction():
                await connection.execute(
                    "UPDATE backend_internal.mutation_receipts "
                    "SET expires_at = now() - interval '1s' "
                    "WHERE scope = $1 AND key = $2",
                    str(user_id),
                    key,
                )
                result = await replay_mutation(
                    connection,
                    scope=str(user_id),
                    key=key,
                    operation="updateMyProfile",
                    payload=payload,
                    execute=lambda: load_profile(connection, user_id),
                    model=UserProfileResponse,
                    user_id=user_id,
                    authorize_replay=authorize,
                )
                assert result.id == user_id
        finally:
            await connection.close()

    asyncio.run(check())


@pytest.mark.parametrize("avatar", ["fox_classic", "fox_leaf", "fox_glasses", "fox_crown"])
def test_profile_accepts_builtin_avatars(oauth_client: TestClient, avatar: str) -> None:
    session = exchange(oauth_client)
    bearer = {"Authorization": f"Bearer {session['access_token']}"}
    response = oauth_client.patch(
        "/api/v1/users/me",
        headers={**bearer, "Idempotency-Key": str(uuid7())},
        json={"avatar_url": avatar},
    )
    assert response.status_code == 200
    assert response.json()["avatar_url"] == avatar
    assert oauth_client.get("/api/v1/users/me", headers=bearer).json()["avatar_url"] == avatar


def test_disabled_google_refresh_commits_revocation(oauth_client: TestClient) -> None:
    settings = app.state.settings
    settings.academic_lab_allow_google_oauth = True
    session = exchange(oauth_client, provider="google")
    settings.academic_lab_allow_google_oauth = False
    response = oauth_client.post(
        "/api/v1/auth/refresh",
        json={"refresh_token": session["refresh_token"], "device_fingerprint": FINGERPRINT},
    )
    assert response.status_code == 401
    assert response.json()["error_code"] == "REFRESH_TOKEN_EXPIRED_OR_REVOKED"

    async def check() -> None:
        connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
        try:
            sessions = await connection.fetch(
                "SELECT revoked_at FROM auth_refresh_sessions WHERE user_id = $1",
                UUID(session["user"]["id"]),
            )
            assert len(sessions) == 1
            assert sessions[0]["revoked_at"] is not None
        finally:
            await connection.close()

    asyncio.run(check())
    settings.academic_lab_allow_google_oauth = True
    assert (
        oauth_client.post(
            "/api/v1/auth/refresh",
            json={"refresh_token": session["refresh_token"], "device_fingerprint": FINGERPRINT},
        ).status_code
        == 401
    )


def test_shop_missing_item_returns_catalog_404(oauth_client: TestClient) -> None:
    session = exchange(oauth_client)
    response = oauth_client.post(
        "/api/v1/shop/orders",
        headers={
            "Authorization": f"Bearer {session['access_token']}",
            "Idempotency-Key": str(uuid7()),
        },
        json={"items": [{"shop_item_id": str(uuid4()), "quantity": 1}]},
    )
    assert response.status_code == 404
    assert response.json()["error_code"] == "SHOP_ITEM_NOT_FOUND"


@pytest.mark.parametrize("expired", [False, True])
def test_step_cap_ignores_only_expired_receipts(oauth_client: TestClient, expired: bool) -> None:
    session = exchange(oauth_client)
    key = uuid7()
    headers = {"Authorization": f"Bearer {session['access_token']}", "Idempotency-Key": str(key)}
    response = oauth_client.patch(
        "/api/v1/users/me", headers=headers, json={"display_name": "Step cap test"}
    )
    assert response.status_code == 200

    async def check() -> None:
        connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
        await configure_connection(connection)
        user_id = UUID(session["user"]["id"])
        try:
            if expired:
                await connection.execute(
                    "UPDATE backend_internal.mutation_receipts "
                    "SET expires_at = now() - interval '1s' "
                    "WHERE scope = $1 AND key = $2",
                    str(user_id),
                    key,
                )
        finally:
            await connection.close()

    asyncio.run(check())
    response = oauth_client.put(
        "/api/v1/activity/steps/daily",
        headers=headers,
        json={
            "activity_date": datetime.now(MOSCOW_OFFSET).date().isoformat(),
            "timezone_offset_minutes": 180,
            "raw_sensor_steps": 100_001,
        },
    )
    assert response.status_code == (422 if expired else 409)
    assert response.json()["error_code"] == (
        "ANTIFRAUD_DAILY_STEP_CAP_EXCEEDED" if expired else "IDEMPOTENCY_KEY_PAYLOAD_MISMATCH"
    )


@pytest.mark.parametrize("freezes", [0, 1])
def test_late_steps_reconnect_streak_and_refund_freeze(
    oauth_client: TestClient, freezes: int
) -> None:
    session = exchange(oauth_client)
    bearer = {"Authorization": f"Bearer {session['access_token']}"}
    today = datetime.now(UTC).date()

    async def seed_freezes() -> None:
        connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
        try:
            data = session["user"]
            assert isinstance(data, dict)
            await connection.execute(
                "UPDATE users SET streak_freeze_count = $2 WHERE id = $1", UUID(data["id"]), freezes
            )
        finally:
            await connection.close()

    asyncio.run(seed_freezes())
    for days_ago in (2, 0, 1, 1):
        response = oauth_client.put(
            "/api/v1/activity/steps/daily",
            headers={**bearer, "Idempotency-Key": str(uuid7())},
            json={
                "activity_date": (today - timedelta(days=days_ago)).isoformat(),
                "timezone_offset_minutes": 0,
                "raw_sensor_steps": 1000,
            },
        )
        assert response.status_code == 200, response.text
    profile = oauth_client.get("/api/v1/users/me", headers=bearer).json()
    assert profile["current_streak_days"] == profile["longest_streak_days"] == 3
    assert profile["streak_freeze_count"] == freezes


def test_cached_access_token_still_expires(
    oauth_client: TestClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    session = exchange(oauth_client)
    headers = {"Authorization": f"Bearer {session['access_token']}"}
    assert oauth_client.get("/api/v1/users/me", headers=headers).status_code == 200

    expires_after = time.time() + int(str(session["expires_in_seconds"])) + 1
    monkeypatch.setattr(dependencies, "time", lambda: expires_after)
    expired = oauth_client.get("/api/v1/users/me", headers=headers)
    assert expired.status_code == 401
    assert expired.json()["error_code"] == "AUTH_TOKEN_EXPIRED"


def test_login_returns_same_profile_and_consent_is_idempotent(oauth_client: TestClient) -> None:
    session = exchange(oauth_client)
    other = exchange(oauth_client)
    assert session["user"] == other["user"]
    headers = {"Authorization": f"Bearer {session['access_token']}"}

    profile = oauth_client.get("/api/v1/users/me", headers=headers)
    assert profile.status_code == 200
    assert len(profile.json()["friend_code"]) == 13
    assert "leaf_sprout_hat" in profile.json()["mascot"]["unlocked_accessory_codes"]

    profile_key = {**headers, "Idempotency-Key": str(uuid7())}
    profile_changes = {"daily_step_goal": 9000, "avatar_url": None}
    settings = oauth_client.patch(
        "/api/v1/users/me",
        headers=profile_key,
        json=profile_changes,
    )
    assert settings.status_code == 200, settings.text
    assert settings.json()["daily_step_goal"] == 9000
    blocked = oauth_client.patch(
        "/api/v1/users/me",
        headers={**headers, "Idempotency-Key": str(uuid7())},
        json={"is_gps_tracking_enabled": True},
    )
    assert blocked.json()["error_code"] == "FZ152_GEOLOCATION_CONSENT_MISSING"

    payload = {
        "policy_version": "1.0.0-2026",
        "action": "revoked",
        "consent_scope": {
            "personal_data_152fz": False,
            "health_steps_sensor": False,
            "background_geolocation": False,
        },
    }
    mutation = {**headers, "Idempotency-Key": str(uuid7())}
    result = oauth_client.post("/api/v1/users/me/consents", headers=mutation, json=payload)
    repeat = oauth_client.post("/api/v1/users/me/consents", headers=mutation, json=payload)
    assert result.status_code == 201
    assert repeat.json() == result.json()
    profile_replay = oauth_client.patch(
        "/api/v1/users/me", headers=profile_key, json=profile_changes
    )
    assert profile_replay.status_code == 403
    assert profile_replay.json()["error_code"] == "FZ152_CONSENT_REVOKED"
    history = oauth_client.get("/api/v1/users/me/consents", headers=headers)
    assert history.json()["is_152fz_consent_active"] is False
    assert len(history.json()["entries"]) == 2
    assert exchange(oauth_client)["user"]["is_152fz_consent_active"] is False


def test_experiment_assignment_switch_consent_and_erasure(
    oauth_client: TestClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    password = uuid4().hex
    monkeypatch.setattr(app.state.settings, "admin_password", SecretStr(password))
    auth = (app.state.settings.admin_username, password)
    endpoint = "/api/v1/users/me/experiment"
    session = exchange(oauth_client)
    bearer = {"Authorization": f"Bearer {session['access_token']}"}
    # These requests also cover auxiliary endpoints outside the canonical OpenAPI manifest.
    oauth_client.event_hooks["response"].clear()
    assert oauth_client.get(endpoint).status_code == 401
    first = oauth_client.get(endpoint, headers=bearer)
    assert first.status_code == 200
    assert first.headers["Cache-Control"] == "no-store"
    assignment = first.json()
    assert set(assignment) == {"anon_user_id", "ab_group"}
    anon_id = UUID(assignment["anon_user_id"])
    assert anon_id.version == 4 and str(anon_id) != session["user"]["id"]
    baseline = "A" if sha256(anon_id.bytes + b"ecotrack-ec31-v1").digest()[0] < 128 else "B"
    assert assignment["ab_group"] == baseline
    next_group = "B" if baseline == "A" else "A"

    panel = oauth_client.get("/admin", auth=auth)
    assert panel.status_code == 200
    token = re.search(r'name="csrf_token" value="([a-f0-9]+)"', panel.text)
    assert token is not None
    data = {"anon_user_id": str(anon_id), "ab_group": next_group, "csrf_token": token[1]}
    action = "/admin/experiment/group"
    assert oauth_client.post(action, data=data).status_code == 401
    assert (
        oauth_client.post(action, auth=auth, data={**data, "csrf_token": "invalid"}).status_code
        == 403
    )
    assert oauth_client.post(action, auth=auth, data={**data, "ab_group": "C"}).status_code == 422

    changed = oauth_client.post(action, auth=auth, data=data, follow_redirects=True)
    assert changed.status_code == 200
    counts_pattern = r"<b>(\d+)</b><span>Группа ([AB])</span>"
    before_counts = {group: int(count) for count, group in re.findall(counts_pattern, panel.text)}
    after_counts = {group: int(count) for count, group in re.findall(counts_pattern, changed.text)}
    assert after_counts[baseline] == before_counts[baseline] - 1
    assert after_counts[next_group] == before_counts[next_group] + 1
    assert oauth_client.get(endpoint, headers=bearer).json() == {
        "anon_user_id": str(anon_id),
        "ab_group": next_group,
    }

    other = exchange(oauth_client)
    other_bearer = {"Authorization": f"Bearer {other['access_token']}"}
    assert oauth_client.get(endpoint, headers=other_bearer).json()["ab_group"] == next_group
    reset = oauth_client.post(
        action, auth=auth, data={**data, "ab_group": baseline}, follow_redirects=False
    )
    assert reset.status_code == 303
    assert oauth_client.get(endpoint, headers=other_bearer).json() == assignment

    consent = oauth_client.post(
        "/api/v1/users/me/consents",
        headers={**other_bearer, "Idempotency-Key": str(uuid7())},
        json={
            "policy_version": "1.0.0-2026",
            "action": "revoked",
            "consent_scope": {
                "personal_data_152fz": False,
                "health_steps_sensor": False,
                "background_geolocation": False,
            },
        },
    )
    assert consent.status_code == 201
    blocked = oauth_client.get(endpoint, headers=other_bearer)
    assert blocked.status_code == 403
    assert blocked.json()["error_code"] == "FZ152_CONSENT_REVOKED"

    deleted = oauth_client.request(
        "DELETE",
        "/api/v1/users/me",
        headers={**other_bearer, "Idempotency-Key": str(uuid7())},
        json={"confirmation_phrase": "DELETE_MY_DATA_152FZ", "deletion_reason": "Test"},
    )
    assert deleted.status_code == 200
    assert oauth_client.get(endpoint, headers=other_bearer).status_code == 401
    missing = oauth_client.post(action, auth=auth, data=data, follow_redirects=True)
    assert "Анонимный ID не найден" in missing.text


def test_refresh_reuse_revokes_sessions_and_logout_revokes_current(
    oauth_client: TestClient,
) -> None:
    session = exchange(oauth_client)
    refresh = {"refresh_token": session["refresh_token"], "device_fingerprint": FINGERPRINT}
    response = oauth_client.post("/api/v1/auth/refresh", json=refresh)
    assert response.status_code == 200, response.text
    rotated = response.json()
    assert rotated["refresh_token"] != session["refresh_token"]
    replay = oauth_client.post("/api/v1/auth/refresh", json=refresh)
    assert replay.status_code == 401
    assert replay.json()["error_code"] == "REFRESH_TOKEN_EXPIRED_OR_REVOKED"
    rejected = oauth_client.get(
        "/api/v1/users/me", headers={"Authorization": f"Bearer {rotated['access_token']}"}
    )
    assert rejected.status_code == 401

    active = exchange(oauth_client)
    headers = {"Authorization": f"Bearer {active['access_token']}"}
    bbox = "/api/v1/map/waste-points?min_lat=0&max_lat=1&min_lon=0&max_lon=1&zoom=14"
    stats = "/api/v1/stats/emissions?period=days"
    for path in (bbox, stats):
        assert oauth_client.get(path, headers=headers).status_code == 200
    logout = oauth_client.post(
        "/api/v1/auth/logout", headers=headers, json={"refresh_token": active["refresh_token"]}
    )
    assert logout.status_code == 204
    for path in ("/api/v1/users/me", bbox, stats):
        assert oauth_client.get(path, headers=headers).status_code == 401
    steps = oauth_client.put(
        "/api/v1/activity/steps/daily",
        headers={**headers, "Idempotency-Key": str(uuid7())},
        json={
            "activity_date": (datetime.now(UTC).date() - timedelta(days=1)).isoformat(),
            "timezone_offset_minutes": 0,
            "raw_sensor_steps": 100,
        },
    )
    assert steps.status_code == 401


def test_steps_replay_awards_once_and_updates_statistics(oauth_client: TestClient) -> None:
    session = exchange(oauth_client)
    headers = {"Authorization": f"Bearer {session['access_token']}"}
    day = (datetime.now(UTC).date() - timedelta(days=1)).isoformat()
    body = {
        "activity_date": day,
        "raw_sensor_steps": 5000,
        "timezone_offset_minutes": 0,
        "stride_length_cm": 80,
    }
    missing = oauth_client.put("/api/v1/activity/steps/daily", headers=headers, json=body)
    assert missing.status_code == 400
    assert missing.json()["error_code"] == "INVALID_IDEMPOTENCY_KEY"
    mutation = {**headers, "Idempotency-Key": str(uuid7())}
    null_stride = oauth_client.put(
        "/api/v1/activity/steps/daily", headers=mutation, json={**body, "stride_length_cm": None}
    )
    assert null_stride.status_code == 422
    first = oauth_client.put("/api/v1/activity/steps/daily", headers=mutation, json=body)
    assert first.status_code == 200, first.text
    assert first.json()["points_delta_applied"] == 50
    assert first.json()["total_co2_saved_grams"] == 184
    repeated = oauth_client.put("/api/v1/activity/steps/daily", headers=mutation, json=body)
    assert repeated.status_code == 200
    assert repeated.json() == first.json()
    assert repeated.json()["points_balance"] == 150
    newer = oauth_client.put(
        "/api/v1/activity/steps/daily",
        headers={**headers, "Idempotency-Key": str(uuid7())},
        json={**body, "raw_sensor_steps": 5200},
    )
    assert newer.status_code == 200, newer.text
    assert newer.json()["points_balance"] == 152
    stale = oauth_client.put("/api/v1/activity/steps/daily", headers=mutation, json=body)
    assert stale.json() == first.json()
    changed = oauth_client.put(
        "/api/v1/activity/steps/daily", headers=mutation, json={**body, "raw_sensor_steps": 5200}
    )
    assert changed.status_code == 409
    assert changed.json()["error_code"] == "IDEMPOTENCY_KEY_PAYLOAD_MISMATCH"
    overview = oauth_client.get(
        f"/api/v1/stats/emissions?period=days&reference_date={day}", headers=headers
    )
    assert overview.status_code == 200, overview.text
    assert overview.json()["period_total_steps"] == 5200
    assert overview.json()["period_total_co2_saved_grams"] == 191
    assert len(overview.json()["buckets"]) == 7
    for period in ("weeks", "months"):
        overview = oauth_client.get(
            f"/api/v1/stats/emissions?period={period}&reference_date={day}", headers=headers
        )
        assert overview.status_code == 200, overview.text
        assert overview.json()["period_total_steps"] == 5200
        buckets = overview.json()["buckets"]
        assert len(buckets) == 12
        assert buckets[-1]["end_date"] == day
        assert buckets[-1]["validated_steps"] == 5200
    history = oauth_client.get("/api/v1/stats/history", headers=headers)
    assert history.status_code == 200, history.text
    assert history.json()["total_count"] == 1
    assert history.json()["items"][0]["validated_steps"] == 5200


def test_gps_batch_and_allocation_recalculate_co2(oauth_client: TestClient) -> None:
    session = exchange(oauth_client)
    bearer = {"Authorization": f"Bearer {session['access_token']}"}
    yesterday = (datetime.now(UTC) + timedelta(hours=3)).date() - timedelta(days=1)
    start = datetime.combine(yesterday, datetime.min.time(), UTC) + timedelta(hours=12)
    batch = {
        "activity_date": yesterday.isoformat(),
        "points": [
            {
                "seq_no": seq,
                "recorded_at": (start + timedelta(seconds=15 * seq)).isoformat(),
                "lat": 55.7500 + 0.00010 * seq,
                "lon": 37.6100,
                "accuracy_m": 2.4,
                "speed_mps": 0.7,
                "cumulative_steps": 50 + seq * 10,
            }
            for seq in range(3)
        ],
    }
    headers = {**bearer, "Idempotency-Key": str(uuid7())}
    batch_path = "/api/v1/activity/tracks/points:batch"
    blocked = oauth_client.post(batch_path, headers=headers, json=batch)
    assert blocked.status_code == 403
    assert blocked.json()["error_code"] == "FZ152_GEOLOCATION_CONSENT_MISSING"
    consent = oauth_client.post(
        "/api/v1/users/me/consents",
        headers={**bearer, "Idempotency-Key": str(uuid7())},
        json={
            "policy_version": "1.0.0-2026",
            "action": "updated",
            "consent_scope": {
                "personal_data_152fz": True,
                "health_steps_sensor": True,
                "background_geolocation": True,
            },
        },
    )
    assert consent.status_code == 201
    first = oauth_client.post(batch_path, headers=headers, json=batch)
    assert first.status_code == 200, first.text
    assert first.json()["ingested_count"] == 3
    assert 22 < first.json()["total_gps_walking_distance_m"] < 23
    retry = oauth_client.post(batch_path, headers=headers, json=batch)
    assert retry.status_code == 200
    assert retry.json()["ingested_count"] == 0
    assert retry.json()["total_point_count"] == 3
    last = {
        **batch["points"][-1],
        "seq_no": 3,
        "recorded_at": (start + timedelta(seconds=45)).isoformat(),
        "lat": 55.7508,
    }
    continuation = oauth_client.post(
        batch_path,
        headers={**bearer, "Idempotency-Key": str(uuid7())},
        json={**batch, "points": [last]},
    )
    assert continuation.status_code == 200, continuation.text
    assert continuation.json()["total_point_count"] == 4

    async def age_gps_summary() -> None:
        connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
        try:
            await connection.execute(
                """
                UPDATE daily_step_summaries SET last_synced_at = now() - interval '60 seconds'
                WHERE user_id = $1 AND activity_date = $2
                """,
                UUID(session["user"]["id"]),
                yesterday,
            )
        finally:
            await connection.close()

    asyncio.run(age_gps_summary())
    update = oauth_client.put(
        "/api/v1/activity/steps/daily",
        headers={**bearer, "Idempotency-Key": str(uuid7())},
        json={
            "activity_date": yesterday.isoformat(),
            "timezone_offset_minutes": 180,
            "raw_sensor_steps": 5000,
            "stride_length_cm": 80,
        },
    )
    assert update.status_code == 200, update.text
    route_path = f"/api/v1/activity/daily/{yesterday}"
    detail = oauth_client.get(route_path, headers=bearer)
    assert detail.status_code == 200, detail.text
    assert detail.json()["is_editable"]
    assert [point["motion_class"] for point in detail.json()["track_points"]] == [
        "stationary",
        "walking",
        "walking",
        "vehicle_suspected",
    ]
    allocation = {
        "idempotency_key": str(uuid7()),
        "start_seq_no": 0,
        "end_seq_no": 2,
        "replaced_transport_mode": "car_sedan",
    }
    request = {"allocations": [allocation]}
    annotation_headers = {**bearer, "Idempotency-Key": str(uuid7())}
    annotated = oauth_client.put(
        f"{route_path}/allocations", headers=annotation_headers, json=request
    )
    assert annotated.status_code == 200, annotated.text
    details = annotated.json()
    assert details["co2_delta_applied_grams"] > 0
    assert details["summary"]["points_balance"] == 150
    segment = details["allocations"][0]
    assert segment["segment_steps"] == 20
    assert len(segment["coordinates"]) == 3
    replay = oauth_client.put(f"{route_path}/allocations", headers=annotation_headers, json=request)
    assert replay.status_code == 200
    assert replay.json() == details
    assert replay.json()["allocations"][0]["id"] == segment["id"]
    overlapping = oauth_client.put(
        f"{route_path}/allocations",
        headers={**bearer, "Idempotency-Key": str(uuid7())},
        json={"allocations": [allocation, {**allocation, "idempotency_key": str(uuid7())}]},
    )
    assert overlapping.status_code == 409
    assert overlapping.json()["error_code"] == "SEGMENT_OVERLAP_CONFLICT"
    vehicle = oauth_client.put(
        f"{route_path}/allocations",
        headers={**bearer, "Idempotency-Key": str(uuid7())},
        json={"allocations": [{**allocation, "idempotency_key": str(uuid7()), "end_seq_no": 3}]},
    )
    assert vehicle.status_code == 422
    assert vehicle.json()["error_code"] == "SEGMENT_CONTAINS_VEHICLE_MOTION"
    delete_path = f"{route_path}/allocations/{segment['id']}"
    delete_headers = {**bearer, "Idempotency-Key": str(uuid7())}
    deleted = oauth_client.delete(delete_path, headers=delete_headers)
    assert deleted.status_code == 200, deleted.text
    assert deleted.json()["allocations"] == []
    assert deleted.json()["summary"]["total_co2_saved_grams"] == 184
    assert deleted.json()["co2_delta_applied_grams"] == -details["co2_delta_applied_grams"]
    assert oauth_client.delete(delete_path, headers=delete_headers).json() == deleted.json()

    async def check_forest_contribution() -> None:
        connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
        try:
            row = await connection.fetchrow(
                """
                SELECT p.contributed_steps, p.contributed_co2_grams
                FROM shared_forest_contributions p
                JOIN shared_forest_challenges c ON c.id = p.challenge_id
                WHERE p.user_id = $1 AND $2 BETWEEN c.week_start_date AND c.week_end_date
                """,
                UUID(session["user"]["id"]),
                yesterday,
            )
            assert row is not None
            assert row["contributed_steps"] == 5000
            assert row["contributed_co2_grams"] == 184
        finally:
            await connection.close()

    asyncio.run(check_forest_contribution())


def test_vehicle_changes_only_personal_transport_preset(oauth_client: TestClient) -> None:
    session = exchange(oauth_client)
    bearer = {"Authorization": f"Bearer {session['access_token']}"}
    preset_path = "/api/v1/transport/presets"
    vehicle_path = "/api/v1/users/me/vehicle"
    original = oauth_client.get(preset_path, headers=bearer)
    assert original.status_code == 200, original.text
    initial = {item["mode_code"]: item for item in original.json()["presets"]}
    assert len(initial) == 8
    assert initial["personal_car"]["co2_grams_per_km"] == 192
    body = {"vehicle_name": "Авто", "fuel": "petrol_95", "consumption_per_100km": 8.5}
    mutation = {**bearer, "Idempotency-Key": str(uuid7())}
    saved = oauth_client.put(vehicle_path, headers=mutation, json=body)
    assert saved.status_code == 200, saved.text
    assert saved.json()["computed_co2_g_per_km"] == 198.05
    assert saved.json()["computed_co2_g_per_meter"] == 0.19805
    retry = oauth_client.put(vehicle_path, headers=mutation, json=body)
    assert retry.status_code == 200
    assert retry.json() == saved.json()
    read = oauth_client.get(vehicle_path, headers=bearer)
    assert read.json() == saved.json()
    new = oauth_client.get(preset_path, headers=bearer)
    assert new.status_code == 200, new.text
    updated = {item["mode_code"]: item for item in new.json()["presets"]}
    assert updated.pop("personal_car")["co2_grams_per_km"] == 198.05
    initial.pop("personal_car")
    assert initial == updated
    deleted = oauth_client.delete(vehicle_path, headers={**bearer, "Idempotency-Key": str(uuid7())})
    assert deleted.status_code == 204
    assert oauth_client.get(vehicle_path, headers=bearer).status_code == 404
    assert oauth_client.get(preset_path, headers=bearer).json() == original.json()


ORDER_URL = "/api/v1/shop/orders"
LEDGER_URL = "/api/v1/ledger"
FREEZE_URL = "/api/v1/shop/virtual-items/streak-freeze:activate"
DONATION_ID = UUID("01950000-0000-7000-8000-000000000102")


async def _credit(connection: asyncpg.Connection, user_id: UUID, points: int) -> None:
    await connection.execute(
        """
        INSERT INTO point_ledger (user_id, idempotency_key, operation_type, points_delta,
                                  description)
        VALUES ($1, $2, 'admin_adjustment', $3, 'Test balance')
        """,
        user_id,
        uuid7(),
        points,
    )


def _fund_shop_user(user_id: str, points: int) -> None:
    async def fund() -> None:
        connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
        try:
            await _credit(connection, UUID(user_id), points)
        finally:
            await connection.close()

    asyncio.run(fund())


@pytest.mark.parametrize("stock_item", [3], indirect=True)
def test_shop_order_replay_and_ledger(stock_item: str, oauth_client: TestClient) -> None:
    session = exchange(oauth_client)
    bearer = {"Authorization": f"Bearer {session['access_token']}"}
    result = oauth_client.get(
        "/api/v1/shop/items",
        headers=bearer,
        params={"category": "еда и напитки", "item_type": "partner_qr", "search": "КОФЕ"},
    )
    assert result.status_code == 200, result.text
    catalog = result.json()
    (item,) = catalog["items"]
    assert item["sku"] == "DEMO-COFFEE-30"
    assert item["partner"]["slug"] == "zelenaya-chashka"
    assert "Виртуальные бонусы" in catalog["categories"]
    body = {"items": [{"shop_item_id": stock_item, "quantity": 2}]}
    mutation = {**bearer, "Idempotency-Key": str(uuid7())}
    no_points = oauth_client.post(ORDER_URL, json=body, headers=mutation)
    assert no_points.status_code == 409, no_points.text
    assert no_points.json()["error_code"] == "INSUFFICIENT_POINTS_BALANCE"
    _fund_shop_user(session["user"]["id"], 1000)
    created = oauth_client.post(ORDER_URL, json=body, headers=mutation)
    assert created.status_code == 201, created.text
    order = created.json()
    assert order["total_points"] == 500
    assert order["item_count"] == 2
    assert order["remaining_points_balance"] == 600
    (line,) = order["line_items"]
    assert line["coupon_code"] in line["qr_payload"]
    assert line["expires_at"]
    assert oauth_client.post(ORDER_URL, json=body, headers=mutation).json() == order

    one = {"items": [{"shop_item_id": stock_item, "quantity": 1}]}
    mismatch = oauth_client.post(ORDER_URL, json=one, headers=mutation)
    assert mismatch.status_code == 409
    assert mismatch.json()["error_code"] == "IDEMPOTENCY_KEY_PAYLOAD_MISMATCH"
    limited = oauth_client.post(
        ORDER_URL, json=one, headers={**bearer, "Idempotency-Key": str(uuid7())}
    )
    assert limited.status_code == 409
    assert limited.json()["error_code"] == "SHOP_DAILY_USER_LIMIT_EXCEEDED"
    ledger = oauth_client.get(LEDGER_URL, headers=bearer, params={"limit": 1}).json()
    assert (ledger["points_balance"], ledger["lifetime_points_earned"]) == (600, 1100)
    assert ledger["total_count"] == 3
    (debit,) = ledger["items"]
    assert debit["points_delta"] == -500
    assert debit["reference_entity_id"] == order["id"]
    assert oauth_client.get(ORDER_URL, headers=bearer).json() == {
        "orders": [order],
        "total_count": 1,
    }
    other = exchange(oauth_client, "second-provider-code")
    other_bearer = {"Authorization": f"Bearer {other['access_token']}"}
    assert oauth_client.get(ORDER_URL, headers=other_bearer).json() == {
        "orders": [],
        "total_count": 0,
    }
    collision = oauth_client.post(
        ORDER_URL,
        json=body,
        headers={**other_bearer, "Idempotency-Key": mutation["Idempotency-Key"]},
    )
    assert collision.json()["error_code"] == "IDEMPOTENCY_KEY_PAYLOAD_MISMATCH"


@pytest.fixture
def stock_item(request: pytest.FixtureRequest) -> Iterator[str]:
    item_id = uuid7()
    stock = getattr(request, "param", 1)

    async def update_stock(*, create: bool) -> None:
        connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
        try:
            if create:
                await connection.execute(
                    """
                    INSERT INTO shop_items (id, sku, item_type, title, subtitle, description,
                                            price_points, stock_quantity, max_per_user_per_day,
                                            image_asset_key)
                    VALUES ($1, $2, 'partner_qr', 'Test', '', 'Test stock', 250, $3, 2, 'test')
                    """,
                    item_id,
                    str(item_id),
                    stock,
                )
            else:
                await connection.execute("DELETE FROM shop_items WHERE id = $1", item_id)
        finally:
            await connection.close()

    asyncio.run(update_stock(create=True))
    try:
        yield str(item_id)
    finally:
        asyncio.run(update_stock(create=False))


def test_shop_does_not_oversell_last_coupon(stock_item: str, oauth_client: TestClient) -> None:
    sessions = [exchange(oauth_client), exchange(oauth_client, "second-provider-code")]
    bearers = []
    for session in sessions:
        bearers.append({"Authorization": f"Bearer {session['access_token']}"})
        _fund_shop_user(session["user"]["id"], 250)
    body = {"items": [{"shop_item_id": stock_item, "quantity": 1}]}
    with ThreadPoolExecutor(max_workers=2) as executor:
        purchases = [
            executor.submit(
                oauth_client.post,
                ORDER_URL,
                json=body,
                headers={**bearer, "Idempotency-Key": str(uuid7())},
            )
            for bearer in bearers
        ]
        results = [purchase.result(timeout=15) for purchase in purchases]
    assert sorted(result.status_code for result in results) == [201, 409], [
        result.text for result in results
    ]
    for bearer, result in zip(bearers, results, strict=True):
        ledger = oauth_client.get(LEDGER_URL, headers=bearer).json()
        if result.status_code == 409:
            assert result.json()["error_code"] == "SHOP_ITEM_OUT_OF_STOCK"
            assert (ledger["points_balance"], ledger["total_count"]) == (350, 2)
        else:
            assert (ledger["points_balance"], ledger["total_count"]) == (100, 3)


def test_shop_grants_virtual_inventory_and_freeze_can_be_activated_once(
    oauth_client: TestClient,
) -> None:
    session = exchange(oauth_client)
    _fund_shop_user(session["user"]["id"], 2000)
    bearer = {"Authorization": f"Bearer {session['access_token']}"}
    items = [
        {"shop_item_id": "01950000-0000-7000-8000-000000000101", "quantity": 2},
        {"shop_item_id": "01950000-0000-7000-8000-000000000103", "quantity": 1},
    ]
    order = oauth_client.post(
        ORDER_URL,
        json={"items": items},
        headers={**bearer, "Idempotency-Key": str(uuid7())},
    )
    assert order.status_code == 201, order.text
    assert order.json()["item_count"] == 3
    profile = oauth_client.get("/api/v1/users/me", headers=bearer).json()
    assert profile["streak_freeze_count"] == 2
    assert "knit_green_scarf" in profile["mascot"]["unlocked_accessory_codes"]
    duplicate = oauth_client.post(
        ORDER_URL,
        json={"items": items[1:]},
        headers={**bearer, "Idempotency-Key": str(uuid7())},
    )
    assert duplicate.json()["error_code"] == "SHOP_ACCESSORY_ALREADY_OWNED"
    mutation = {**bearer, "Idempotency-Key": str(uuid7())}
    without_streak = oauth_client.post(FREEZE_URL, headers=mutation)
    assert without_streak.status_code == 400
    assert without_streak.json()["error_code"] == "STREAK_FREEZE_NOT_NEEDED"
    today = datetime.now(MOSCOW_OFFSET).date()
    for days_ago in (3, 2):
        synced = oauth_client.put(
            "/api/v1/activity/steps/daily",
            headers={**bearer, "Idempotency-Key": str(uuid7())},
            json={
                "activity_date": (today - timedelta(days=days_ago)).isoformat(),
                "timezone_offset_minutes": 180,
                "raw_sensor_steps": 1_000,
            },
        )
        assert synced.status_code == 200, synced.text
        if days_ago == 3:
            expired = oauth_client.post(FREEZE_URL, headers=mutation)
            assert expired.status_code == 400
            assert expired.json()["error_code"] == "STREAK_FREEZE_NOT_NEEDED"
    activated = oauth_client.post(FREEZE_URL, headers=mutation)
    assert activated.status_code == 200, activated.text
    assert activated.json()["streak_freeze_count"] == 1
    assert oauth_client.post(FREEZE_URL, headers=mutation).json() == activated.json()
    second = oauth_client.post(FREEZE_URL, headers={**bearer, "Idempotency-Key": str(uuid7())})
    assert second.json()["error_code"] == "STREAK_FREEZE_NOT_NEEDED"
    assert oauth_client.get("/api/v1/users/me", headers=bearer).json()["streak_freeze_count"] == 1


def test_shop_donation_unlocks_badge_and_completes_forest(oauth_client: TestClient) -> None:
    session = exchange(oauth_client)
    user_id = UUID(session["user"]["id"])

    async def purchase() -> None:
        connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
        transaction = connection.transaction()
        await transaction.start()
        try:
            # Roll back the challenge and all effects on contributors after this test.
            today = datetime.now(MOSCOW_OFFSET).date()
            iso = today.isocalendar()
            monday = today - timedelta(days=today.weekday())
            await connection.execute(
                """
                INSERT INTO shared_forest_challenges (
                    iso_year, iso_week, week_start_date, week_end_date,
                    title_ru, target_co2_saved_grams
                ) VALUES ($1, $2, $3, $4, 'Test forest', 10000)
                ON CONFLICT (iso_year, iso_week) DO UPDATE SET
                    target_co2_saved_grams =
                        shared_forest_challenges.current_co2_saved_grams + 10000,
                    is_completed = false
                """,
                iso.year,
                iso.week,
                monday,
                monday + timedelta(days=6),
            )
            await _credit(connection, user_id, 2500)
            items = [CartLineInput(shop_item_id=DONATION_ID, quantity=5)]
            key = uuid7()
            order = await checkout(connection, user_id, key, items)
            assert order.remaining_points_balance == 700
            assert await checkout(connection, user_id, key, items) == order
            assert (
                await connection.fetchval(
                    """
                    SELECT contributed_co2_grams FROM shared_forest_contributions
                    WHERE user_id = $1
                    """,
                    user_id,
                )
                == 10000
            )
            assert (
                await connection.fetchval(
                    "SELECT lifetime_co2_saved_grams FROM users WHERE id = $1", user_id
                )
                == 10000
            )
            assert await connection.fetchval(
                """
                SELECT is_completed FROM shared_forest_challenges
                WHERE iso_year = $1 AND iso_week = $2
                """,
                iso.year,
                iso.week,
            )
            awards = await connection.fetch(
                "SELECT badge_code FROM user_badges WHERE user_id = $1", user_id
            )
            assert {row["badge_code"] for row in awards} == {"forest_guardian_10k", "co2_saver_5kg"}
        finally:
            await transaction.rollback()
            await connection.close()

    asyncio.run(purchase())


def test_steps_update_forest_and_award_badges_once(oauth_client: TestClient) -> None:
    session = exchange(oauth_client)
    bearer = {"Authorization": f"Bearer {session['access_token']}"}
    key = str(uuid7())
    headers = {**bearer, "Idempotency-Key": key}
    today = datetime.now(MOSCOW_OFFSET).date()
    body = {
        "activity_date": today.isoformat(),
        "raw_sensor_steps": 10000,
        "timezone_offset_minutes": 180,
        "stride_length_cm": 80,
    }
    forest_url = "/api/v1/challenges/shared-forest/current"
    badges_url = "/api/v1/badges"
    before = oauth_client.get(forest_url, headers=bearer)
    assert before.status_code == 200, before.text
    assert before.json()["my_contributed_co2_grams"] == 0
    steps = oauth_client.put("/api/v1/activity/steps/daily", json=body, headers=headers)
    assert steps.status_code == 200, steps.text
    summary = steps.json()
    assert summary["points_delta_applied"] == 100
    balance = summary["points_balance"]
    assert balance in (300, 350)
    repeat = oauth_client.put("/api/v1/activity/steps/daily", json=body, headers=headers)
    assert repeat.json()["points_balance"] == balance

    forest = oauth_client.get(forest_url, headers=bearer).json()
    assert forest["id"] == before.json()["id"]
    assert forest["my_contributed_co2_grams"] == summary["total_co2_saved_grams"]
    change = forest["current_co2_saved_grams"] - before.json()["current_co2_saved_grams"]
    assert change == summary["total_co2_saved_grams"]
    badges_response = oauth_client.get(badges_url, headers=bearer)
    assert badges_response.status_code == 200, badges_response.text
    badges = badges_response.json()
    assert badges["unlocked_count"] == 1
    badge = next(item for item in badges["badges"] if item["code"] == "first_10k_steps")
    assert badge["is_unlocked"]
    assert badge["awarded_at"]
    assert badge["current_value"] == 10000
    ledger = oauth_client.get(LEDGER_URL, headers=bearer).json()["items"]
    awards = [item["points_delta"] for item in ledger if item["operation_type"] == "badge_reward"]
    assert awards == [100]

    friend = exchange(oauth_client, "second-provider-code")
    friend_bearer = {"Authorization": f"Bearer {friend['access_token']}"}

    async def connect_friends() -> None:
        connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
        try:
            await connection.execute(
                """
                INSERT INTO friendships (requester_id, addressee_id, status)
                VALUES ($1, $2, 'accepted')
                """,
                UUID(friend["user"]["id"]),
                UUID(session["user"]["id"]),
            )
        finally:
            await connection.close()

    asyncio.run(connect_friends())
    ranking = oauth_client.get(forest_url, headers=friend_bearer).json()["top_friends_contributors"]
    (contributor,) = ranking
    assert contributor["user_id"] == session["user"]["id"]
    assert contributor["contributed_steps"] == 10000
    assert contributor["contributed_co2_grams"] == summary["total_co2_saved_grams"]
    privacy = oauth_client.patch(
        "/api/v1/users/me",
        headers={**bearer, "Idempotency-Key": str(uuid7())},
        json={"is_stats_visible_to_friends": False},
    )
    assert privacy.status_code == 200
    assert not oauth_client.get(forest_url, headers=friend_bearer).json()[
        "top_friends_contributors"
    ]


def test_mascot_inventory_lists_locked_and_earned_accessories(oauth_client: TestClient) -> None:
    session = exchange(oauth_client)
    bearer = {"Authorization": f"Bearer {session['access_token']}"}
    path = "/api/v1/mascot/inventory"
    inventory = oauth_client.get(path, headers=bearer)
    assert inventory.status_code == 200, inventory.text
    initial = {item["code"]: item for item in inventory.json()["accessories"]}
    assert initial["leaf_sprout_hat"]["is_unlocked"]
    assert not initial["knit_green_scarf"]["is_unlocked"]
    assert initial["knit_green_scarf"]["acquired_at"] is None
    _fund_shop_user(session["user"]["id"], 450)
    order = oauth_client.post(
        ORDER_URL,
        headers={**bearer, "Idempotency-Key": str(uuid7())},
        json={"items": [{"shop_item_id": "01950000-0000-7000-8000-000000000103", "quantity": 1}]},
    )
    assert order.status_code == 201, order.text
    updated = oauth_client.get(path, headers=bearer)
    scarf = next(
        item for item in updated.json()["accessories"] if item["code"] == "knit_green_scarf"
    )
    assert scarf["is_unlocked"]
    assert scarf["acquired_at"]
    assert not scarf["is_equipped"]
    equip_url = "/api/v1/users/me/mascot/accessory"
    headers = {**bearer, "Idempotency-Key": str(uuid7())}
    missing = oauth_client.put(equip_url, headers=headers, json={"accessory_code": "unknown"})
    assert missing.status_code == 404
    locked = oauth_client.put(equip_url, headers=headers, json={"accessory_code": "solar_shades"})
    assert locked.status_code == 403
    equipped = oauth_client.put(
        equip_url, headers=headers, json={"accessory_code": "knit_green_scarf"}
    )
    assert equipped.status_code == 200, equipped.text
    assert equipped.json()["mascot"]["equipped_accessory_code"] == "knit_green_scarf"
    removed = oauth_client.put(
        equip_url,
        headers={**bearer, "Idempotency-Key": str(uuid7())},
        json={"accessory_code": None},
    )
    assert removed.json()["mascot"]["equipped_accessory_code"] is None


def test_google_lab_requires_phone_and_account_erasure_deletes_session(
    oauth_client: TestClient, monkeypatch: pytest.MonkeyPatch
) -> None:
    # Settings are loaded when the application enters its lifespan.
    monkeypatch.setattr(app.state.settings, "academic_lab_allow_google_oauth", True)
    session = exchange(oauth_client, provider="google")
    headers = {
        "Authorization": f"Bearer {session['access_token']}",
        "Idempotency-Key": str(uuid7()),
    }
    assert session["is_foreign_provider_lab_mode"] is True
    assert session["user"]["requires_formal_phone"] is True
    assert oauth_client.get("/api/v1/badges", headers=headers).json()["error_code"] == (
        "GOOGLE_FORMAL_PHONE_REQUIRED"
    )
    blocked = oauth_client.patch(
        "/api/v1/users/me", headers=headers, json={"display_name": "Changed after phone"}
    )
    assert blocked.status_code == 403
    assert blocked.json()["error_code"] == "GOOGLE_FORMAL_PHONE_REQUIRED"
    bad = oauth_client.post(
        "/api/v1/auth/google-phone", headers=headers, json={"formal_phone_e164": "123"}
    )
    assert bad.json()["error_code"] == "INVALID_FORMAL_PHONE_E164"
    phone = oauth_client.post(
        "/api/v1/auth/google-phone", headers=headers, json={"formal_phone_e164": "+79990000000"}
    )
    assert phone.status_code == 200, phone.text
    assert phone.json()["requires_formal_phone"] is False
    assert oauth_client.get("/api/v1/badges", headers=headers).status_code == 200
    updated = oauth_client.patch(
        "/api/v1/users/me",
        headers={**headers, "Idempotency-Key": str(uuid7())},
        json={"display_name": "Changed after phone"},
    )
    assert updated.status_code == 200
    assert updated.json()["display_name"] == "Changed after phone"
    _fund_shop_user(session["user"]["id"], 100)
    revoked = oauth_client.post(
        "/api/v1/users/me/consents",
        headers={**headers, "Idempotency-Key": str(uuid7())},
        json={
            "policy_version": "1.0.0-2026",
            "action": "revoked",
            "consent_scope": {
                "personal_data_152fz": False,
                "health_steps_sensor": False,
                "background_geolocation": False,
            },
        },
    )
    assert revoked.status_code == 201
    phone_replay = oauth_client.post(
        "/api/v1/auth/google-phone", headers=headers, json={"formal_phone_e164": "+79990000000"}
    )
    assert phone_replay.status_code == 403
    assert phone_replay.json()["error_code"] == "FZ152_CONSENT_REVOKED"
    bad_delete = oauth_client.request(
        "DELETE",
        "/api/v1/users/me",
        headers=headers,
        json={"confirmation_phrase": "NO", "deletion_reason": "Test"},
    )
    assert bad_delete.json()["error_code"] == "FZ152_INVALID_CONFIRMATION_PHRASE"
    erased = oauth_client.request(
        "DELETE",
        "/api/v1/users/me",
        headers=headers,
        json={"confirmation_phrase": "DELETE_MY_DATA_152FZ", "deletion_reason": "Test"},
    )
    assert erased.status_code == 200, erased.text
    receipt = erased.json()
    assert len(receipt["anonymized_user_hash"]) == len(receipt["verification_signature"]) == 64
    replay = oauth_client.request(
        "DELETE",
        "/api/v1/users/me",
        headers=headers,
        json={"confirmation_phrase": "DELETE_MY_DATA_152FZ", "deletion_reason": "Test"},
    )
    assert replay.status_code == 200
    assert replay.json() == receipt
    assert oauth_client.get("/api/v1/users/me", headers=headers).status_code == 401

    async def check_deleted() -> None:
        connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
        try:
            user_id = UUID(session["user"]["id"])
            assert not await connection.fetchval("SELECT 1 FROM users WHERE id = $1", user_id)
            assert not await connection.fetchval(
                "SELECT 1 FROM point_ledger WHERE user_id = $1", user_id
            )
            status = await connection.execute(
                "DELETE FROM fz152_account_deletion_log WHERE id = $1", UUID(receipt["receipt_id"])
            )
            assert status == "DELETE 1"
        finally:
            await connection.close()

    asyncio.run(check_deleted())


def test_friendship_and_nudge_with_push_registration(oauth_client: TestClient) -> None:
    first = exchange(oauth_client)
    second = exchange(oauth_client, "second-provider-code")
    alice = {"Authorization": f"Bearer {first['access_token']}"}
    bob = {"Authorization": f"Bearer {second['access_token']}"}
    request_headers = {**alice, "Idempotency-Key": str(uuid7())}
    request = {"friend_code": second["user"]["friend_code"]}
    sent = oauth_client.post("/api/v1/friends/requests", headers=request_headers, json=request)
    assert sent.status_code == 201, sent.text
    assert (
        oauth_client.post("/api/v1/friends/requests", headers=request_headers, json=request).json()
        == sent.json()
    )
    request_id = sent.json()["id"]
    friends = oauth_client.get("/api/v1/friends", headers=bob)
    assert friends.status_code == 200, friends.text
    assert friends.json()["incoming_requests"][0]["friendship_id"] == request_id
    answer = oauth_client.patch(
        f"/api/v1/friends/requests/{request_id}",
        headers={**bob, "Idempotency-Key": str(uuid7())},
        json={"action": "accept"},
    )
    assert answer.status_code == 200, answer.text
    assert answer.json()["status"] == "accepted"
    board = oauth_client.get("/api/v1/friends/leaderboard", headers=alice)
    assert board.status_code == 200, board.text
    assert len(board.json()["entries"]) == 2
    token = uuid4().hex
    push = oauth_client.post(
        "/api/v1/push/tokens",
        headers={**bob, "Idempotency-Key": str(uuid7())},
        json={"platform": "fcm_android", "token": token, "device_id": "example-device"},
    )
    assert push.status_code == 200, push.text
    assert push.json()["is_enabled"]
    nudge_url = f"/api/v1/friends/{second['user']['id']}/nudge"
    nudge_key = {**alice, "Idempotency-Key": str(uuid7())}
    nudge = oauth_client.post(nudge_url, headers=nudge_key)
    assert nudge.status_code == 200, nudge.text
    assert nudge.json()["push_delivered"] is False
    assert oauth_client.post(nudge_url, headers=nudge_key).json() == nudge.json()
    cooldown = oauth_client.post(nudge_url, headers={**alice, "Idempotency-Key": str(uuid7())})
    assert cooldown.status_code == 429
    assert oauth_client.delete(f"/api/v1/push/tokens/{token}", headers=bob).status_code == 204
    removed = oauth_client.delete(
        f"/api/v1/friends/{second['user']['id']}",
        headers={**alice, "Idempotency-Key": str(uuid7())},
    )
    assert removed.status_code == 204
    replay = oauth_client.post("/api/v1/friends/requests", headers=request_headers, json=request)
    assert replay.status_code == 201
    assert replay.json() == sent.json()
    assert oauth_client.get("/api/v1/friends", headers=bob).json()["incoming_requests"] == []


def test_recycling_point_report_updates_trust_and_rewards_once(oauth_client: TestClient) -> None:
    session = exchange(oauth_client)
    bearer = {"Authorization": f"Bearer {session['access_token']}"}
    root = "/api/v1/map/waste-points"
    key = uuid7()
    suggestion = {
        "title": "Test recycling",
        "accepted_fractions": ["glass"],
        "lat": 0.1,
        "lon": (key.int % 100000) / 10000,
    }
    created = oauth_client.post(
        f"{root}/suggestions", headers={**bearer, "Idempotency-Key": str(key)}, json=suggestion
    )
    assert created.status_code == 201, created.text
    detail = created.json()
    assert detail["status"] == "unverified"
    assert detail["sources"][0]["source_type"] == "community_verified"
    point_id = detail["id"]
    report = {
        "report_type": "confirm_working",
        "user_lat": suggestion["lat"],
        "user_lon": suggestion["lon"],
    }
    report_key = {**bearer, "Idempotency-Key": str(uuid7())}
    bbox = {
        "min_lat": 0,
        "max_lat": 1,
        "min_lon": suggestion["lon"] - 0.1,
        "max_lon": suggestion["lon"] + 0.1,
        "fractions": "glass,paper",
        "include_unverified": "true",
    }
    try:
        before = oauth_client.get(root, headers=bearer, params={**bbox, "zoom": 14})
        assert before.status_code == 200, before.text
        original = next(point for point in before.json()["points"] if point["id"] == point_id)
        assert original["status"] == "unverified"
        active_only = {**bbox, "include_unverified": "false"}
        for zoom in (11, 14):
            empty = oauth_client.get(root, headers=bearer, params={**active_only, "zoom": zoom})
            assert empty.status_code == 200, empty.text
            assert empty.json()["points"] == []
        submitted = oauth_client.post(f"{root}/{point_id}/reports", headers=report_key, json=report)
        assert submitted.status_code == 201, submitted.text
        data = submitted.json()
        assert (data["updated_status"], data["updated_trust_score"]) == ("active", 55)
        assert (
            oauth_client.post(f"{root}/{point_id}/reports", headers=report_key, json=report).json()
            == data
        )
        replay_ledger = oauth_client.get(LEDGER_URL, headers=bearer).json()
        assert (replay_ledger["points_balance"], replay_ledger["total_count"]) == (115, 2)
        for zoom in (11, 14):
            view = oauth_client.get(root, headers=bearer, params={**active_only, "zoom": zoom})
            assert view.status_code == 200, view.text
            payload = WastePointsBboxResponse.model_validate_json(view.content)
            assert payload.total_returned == len(payload.points)
            point = next(item for item in payload.points if item.id == UUID(point_id))
            assert point.status == "active"
            assert point.trust_score == 55
    finally:

        async def remove_point() -> None:
            connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
            try:
                async with connection.transaction():
                    await connection.execute(
                        "DELETE FROM waste_points WHERE id = $1", UUID(point_id)
                    )
                    await connection.execute(
                        "DELETE FROM rso_source_records WHERE external_record_id = $1", str(key)
                    )
            finally:
                await connection.close()

        asyncio.run(remove_point())


def test_consent_audit_uses_peer_and_ignores_untrusted_forwarding(oauth_client: TestClient) -> None:
    session = exchange(oauth_client)
    headers = {
        "Authorization": f"Bearer {session['access_token']}",
        "Idempotency-Key": str(uuid7()),
        "User-Agent": "ecotrack-consent-test",
        "X-Forwarded-For": "198.51.100.22",
    }
    response = oauth_client.post(
        "/api/v1/users/me/consents",
        headers=headers,
        json={
            "policy_version": "1.0.0-2026",
            "action": "granted",
            "consent_scope": {
                "personal_data_152fz": True,
                "health_steps_sensor": True,
                "background_geolocation": False,
            },
        },
    )
    assert response.status_code == 201, response.text

    user = session["user"]
    assert isinstance(user, dict)

    async def check() -> None:
        connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
        try:
            rows = await connection.fetch(
                """
                SELECT host(ip_address) AS ip, user_agent FROM fz152_consent_journal
                WHERE user_id = $1 ORDER BY recorded_at, id
                """,
                UUID(str(user["id"])),
            )
            assert len(rows) == 2
            assert rows[0]["user_agent"] == "testclient"
            assert rows[1]["user_agent"] == "ecotrack-consent-test"
            # TestClient's synthetic peer has no IP address.
            assert rows[1]["ip"] is None
        finally:
            await connection.close()

    asyncio.run(check())


@pytest.mark.parametrize("steps", [100_001, 150_001, 2_147_483_648])
def test_daily_step_ceiling_records_reason_without_reward(
    oauth_client: TestClient, steps: int
) -> None:
    session = exchange(oauth_client)
    headers = {
        "Authorization": f"Bearer {session['access_token']}",
        "Idempotency-Key": str(uuid7()),
    }
    today = datetime.now(MOSCOW_OFFSET).date().isoformat()
    response = oauth_client.put(
        "/api/v1/activity/steps/daily",
        headers=headers,
        json={"activity_date": today, "timezone_offset_minutes": 180, "raw_sensor_steps": steps},
    )
    assert response.status_code == 422
    assert response.json()["error_code"] == "ANTIFRAUD_DAILY_STEP_CAP_EXCEEDED"
    detail = oauth_client.get(f"/api/v1/activity/daily/{today}", headers=headers)
    assert detail.status_code == 200
    summary = detail.json()["summary"]
    assert summary["antifraud_flagged"] is True
    assert summary["antifraud_reason"] == "DAILY_CAP_100K_EXCEEDED"
    assert summary["validated_steps"] == summary["points_awarded_for_day"] == 0


def test_valid_uuid_of_wrong_version_is_rejected(oauth_client: TestClient) -> None:
    session = exchange(oauth_client)
    response = oauth_client.put(
        "/api/v1/activity/steps/daily",
        headers={
            "Authorization": f"Bearer {session['access_token']}",
            "Idempotency-Key": str(uuid4()),
        },
        json={"activity_date": "2026-01-01", "timezone_offset_minutes": 0, "raw_sensor_steps": 1},
    )
    assert response.status_code == 400
    assert response.json()["error_code"] == "INVALID_IDEMPOTENCY_KEY"


@pytest.mark.parametrize("change", ["logout", "consent"])
def test_step_mutation_rechecks_state_after_waiting_for_user_lock(
    oauth_client: TestClient, change: str
) -> None:
    session = exchange(oauth_client)
    user = session["user"]
    assert isinstance(user, dict)
    user_id = UUID(str(user["id"]))

    async def race() -> None:
        dsn = os.environ["TEST_DATABASE_URL"]
        async with asyncio.TaskGroup() as group:
            blocker = await asyncpg.connect(dsn)
            worker = await asyncpg.connect(dsn)
            observer = await asyncpg.connect(dsn)
            try:
                await configure_connection(worker)
                session_id = await blocker.fetchval(
                    "SELECT id FROM auth_refresh_sessions WHERE user_id = $1", user_id
                )
                access = AccessSession(Principal(user_id, session_id), FINGERPRINT)
                body = SyncDailyStepsRequest(
                    activity_date=datetime.now(UTC).date(),
                    timezone_offset_minutes=0,
                    raw_sensor_steps=250,
                )
                async with blocker.transaction():
                    await lock_user(blocker, user_id)

                    async def submit() -> None:
                        expected = {
                            "logout": "AUTH_TOKEN_INVALID",
                            "consent": "FZ152_CONSENT_REVOKED",
                        }[change]
                        with pytest.raises(CatalogException, match=expected):
                            await sync_steps(worker, user_id, uuid7(), body, session=access)

                    task = group.create_task(submit())
                    async with asyncio.timeout(5):
                        # Only PostgreSQL can tell us when the worker is waiting on the lock.
                        while (  # noqa: ASYNC110
                            await observer.fetchval(
                                "SELECT wait_event_type FROM pg_stat_activity WHERE pid = $1",
                                worker.get_server_pid(),
                            )
                            != "Lock"
                        ):
                            await asyncio.sleep(0.01)
                    if change == "logout":
                        await blocker.execute(
                            "UPDATE auth_refresh_sessions SET revoked_at = now() WHERE id = $1",
                            session_id,
                        )
                    else:
                        await blocker.execute(
                            "UPDATE users SET is_152fz_consent_active = false WHERE id = $1",
                            user_id,
                        )
                await task
                assert (
                    await observer.fetchval(
                        "SELECT count(*) FROM daily_step_summaries WHERE user_id = $1", user_id
                    )
                    == 0
                )
            finally:
                await observer.close()
                await worker.close()
                await blocker.close()

    asyncio.run(race())


def test_profile_uses_local_date_at_midnight(oauth_client: TestClient) -> None:
    session = exchange(oauth_client)
    user = session["user"]
    assert isinstance(user, dict)

    async def check() -> None:
        connection = await asyncpg.connect(os.environ["TEST_DATABASE_URL"])
        try:
            await configure_connection(connection)
            async with connection.transaction():
                now = await connection.fetchval("SELECT now()")
                moscow_date = now.astimezone(MOSCOW_OFFSET).date()
                offset = next(
                    minutes
                    for minutes in (-720, 840)
                    if (now + timedelta(minutes=minutes)).date() != moscow_date
                )
                local_date = (now + timedelta(minutes=offset)).date()
                user_id = UUID(str(user["id"]))
                await connection.execute(
                    """
                    WITH summaries AS (
                        INSERT INTO daily_step_summaries (
                            user_id, activity_date, timezone_offset_minutes,
                            auto_default_co2_saved_grams
                        )
                        SELECT $1, $2::date, $4::smallint, daily_co2_goal_grams
                        FROM users WHERE id = $1
                        UNION ALL SELECT $1, $3::date, $4, 0
                        RETURNING id
                    )
                    INSERT INTO backend_internal.step_sync_days (summary_id)
                    SELECT id FROM summaries
                    """,
                    user_id,
                    local_date,
                    moscow_date,
                    offset,
                )
                profile = await load_profile(connection, user_id)
                assert profile.mascot.mood == "thriving"
        finally:
            await connection.close()

    asyncio.run(check())


def test_invalid_utf8_body_returns_catalog_validation_error(oauth_client: TestClient) -> None:
    response = oauth_client.put(
        "/api/v1/activity/steps/daily",
        headers={"Content-Type": "application/json", "Idempotency-Key": str(uuid7())},
        content=b'{"activity_date":"\xff"}',
    )
    assert response.status_code == 422
    payload = response.json()
    assert payload["error_code"] == "VALIDATION_ERROR"
    assert payload["details"] == [{"field": "body", "issue": "JSON body must be encoded as UTF-8"}]


def test_concurrent_retries_with_same_key_do_not_duplicate_steps_or_gps(
    oauth_client: TestClient,
) -> None:
    session = exchange(oauth_client)
    bearer = {"Authorization": f"Bearer {session['access_token']}"}
    consent = oauth_client.post(
        "/api/v1/users/me/consents",
        headers={**bearer, "Idempotency-Key": str(uuid7())},
        json={
            "policy_version": "1.0.0-2026",
            "action": "granted",
            "consent_scope": {
                "personal_data_152fz": True,
                "health_steps_sensor": True,
                "background_geolocation": True,
            },
        },
    )
    assert consent.status_code == 201, consent.text
    moment = datetime.now(MOSCOW_OFFSET)
    today = moment.date().isoformat()
    step_headers = {**bearer, "Idempotency-Key": str(uuid7())}
    step_payload = {"activity_date": today, "timezone_offset_minutes": 180, "raw_sensor_steps": 750}
    with ThreadPoolExecutor(max_workers=2) as executor:
        calls = [
            executor.submit(
                oauth_client.put,
                "/api/v1/activity/steps/daily",
                headers=step_headers,
                json=step_payload,
            )
            for _ in range(2)
        ]
        steps = [call.result(timeout=10) for call in calls]
    assert {reply.status_code for reply in steps} <= {200, 409}
    assert sum(reply.json()["points_delta_applied"] for reply in steps if reply.is_success) == 7
    for reply in steps:
        if reply.status_code == 409:
            assert reply.json()["error_code"] == "IDEMPOTENCY_IN_FLIGHT"

    gps_headers = {**bearer, "Idempotency-Key": str(uuid7())}
    gps_payload = {
        "activity_date": today,
        "points": [
            {
                "seq_no": 0,
                "recorded_at": moment.isoformat(),
                "lat": 55.7,
                "lon": 37.6,
                "accuracy_m": 5,
                "speed_mps": 0,
                "cumulative_steps": 0,
            },
        ],
    }
    with ThreadPoolExecutor(max_workers=2) as executor:
        calls = [
            executor.submit(
                oauth_client.post,
                "/api/v1/activity/tracks/points:batch",
                headers=gps_headers,
                json=gps_payload,
            )
            for _ in range(2)
        ]
        gps = [call.result(timeout=10) for call in calls]
    assert [reply.status_code for reply in gps] == [200, 200]
    assert sorted(reply.json()["ingested_count"] for reply in gps) == [0, 1]
    assert {reply.json()["total_point_count"] for reply in gps} == {1}
