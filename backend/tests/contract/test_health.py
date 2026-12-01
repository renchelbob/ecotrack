import os

import pytest
from fastapi.testclient import TestClient

from app.api import rate_limit
from app.main import app


def test_probes_when_postgres_is_unavailable(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("DATABASE_URL", "postgresql://invalid:invalid@127.0.0.1:1/invalid")
    with TestClient(app) as client:
        health = client.get("/healthz")
        assert health.status_code == 200
        assert health.json()["status"] == "ok"
        readiness = client.get("/readyz")
        assert readiness.status_code == 503
        payload = readiness.json()
        assert payload["error_code"] == "DATABASE_UNAVAILABLE"
        assert set(payload) == {"error_code", "message", "details", "trace_id", "timestamp"}


@pytest.mark.skipif("TEST_DATABASE_URL" not in os.environ, reason="requires real PostGIS")
def test_ready_with_postgis(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("DATABASE_URL", os.environ["TEST_DATABASE_URL"])
    with TestClient(app) as client:
        readiness = client.get("/readyz")
        assert readiness.status_code == 200
        payload = readiness.json()
        assert payload["postgres_connected"] is True
        assert payload["postgis_version"].startswith("3.5")


def test_rate_limit_uses_client_ip_and_exempts_health_probes(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    monkeypatch.setenv("DATABASE_URL", "postgresql://invalid:invalid@127.0.0.1:1/invalid")
    monkeypatch.setenv("RATE_LIMIT_REQUESTS_PER_MINUTE", "2")
    with TestClient(app, client=("192.0.2.17", 1234)) as client:
        for _ in range(2):
            assert client.get("/api/v1/users/me").status_code == 401
        limited = client.get("/api/v1/users/me")
        assert limited.status_code == 429
        assert limited.json()["error_code"] == "RATE_LIMIT_EXCEEDED"
        assert 0 < int(limited.headers["Retry-After"]) <= 60
        assert client.get("/healthz").status_code == 200
    with TestClient(app, client=("192.0.2.18", 1234)) as other:
        assert other.get("/api/v1/users/me").status_code == 401


def test_full_rate_limit_cache_admits_a_new_client(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setattr(rate_limit, "MAX_BUCKETS", 2)
    limiter = rate_limit.RateLimitMiddleware(app)
    assert limiter.retry_after("first", 1, 0) == 0
    assert limiter.retry_after("second", 1, 1) == 0
    assert limiter.retry_after("new", 1, 2) == 0
    assert list(limiter.buckets) == ["second", "new"]
    assert limiter.retry_after("second", 1, 3) == 58
