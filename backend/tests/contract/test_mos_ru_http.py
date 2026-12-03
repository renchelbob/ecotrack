import httpx
import pytest

from app.etl import mos_ru_ingestor


@pytest.mark.parametrize("status", [429, 500, 503])
def test_moscow_portal_retries_transient_responses(
    monkeypatch: pytest.MonkeyPatch, status: int
) -> None:
    calls: list[httpx.Request] = []
    delays: list[int] = []
    rows = [{"global_id": 123, "Cells": {"Name": "Test point"}}]

    def handler(request: httpx.Request) -> httpx.Response:
        calls.append(request)
        assert request.url.params["$skip"] == "500"
        return httpx.Response(status) if len(calls) <= 3 else httpx.Response(200, json=rows)

    monkeypatch.setattr(mos_ru_ingestor, "sleep", delays.append)
    with httpx.Client(transport=httpx.MockTransport(handler)) as client:
        assert mos_ru_ingestor._read_page(client, 123, "test-api-key", 500) == rows
    assert len(calls) == 4
    assert delays == [1, 2, 4]


def test_moscow_portal_retry_limit(monkeypatch: pytest.MonkeyPatch) -> None:
    calls = 0
    delays: list[int] = []

    def handler(_request: httpx.Request) -> httpx.Response:
        nonlocal calls
        calls += 1
        return httpx.Response(503)

    monkeypatch.setattr(mos_ru_ingestor, "sleep", delays.append)
    with (
        httpx.Client(transport=httpx.MockTransport(handler)) as client,
        pytest.raises(RuntimeError, match="returned HTTP 503"),
    ):
        mos_ru_ingestor._read_page(client, 123, "test-api-key", 0)
    assert calls == 4
    assert delays == [1, 2, 4]


@pytest.mark.parametrize(
    ("content", "message"),
    [(b"{broken json", "invalid JSON"), (b'{"error":"bad shape"}', "Expected a list")],
)
def test_moscow_portal_rejects_invalid_json(content: bytes, message: str) -> None:
    with (
        httpx.Client(
            transport=httpx.MockTransport(lambda _request: httpx.Response(200, content=content))
        ) as client,
        pytest.raises(ValueError, match=message),
    ):
        mos_ru_ingestor._read_page(client, 123, "test-api-key", 0)


def test_moscow_portal_does_not_retry_permanent_errors(monkeypatch: pytest.MonkeyPatch) -> None:
    def unexpected_sleep(_delay: int) -> None:
        pytest.fail("Permanent HTTP errors must not be retried")

    monkeypatch.setattr(mos_ru_ingestor, "sleep", unexpected_sleep)
    with (
        httpx.Client(transport=httpx.MockTransport(lambda _request: httpx.Response(403))) as client,
        pytest.raises(RuntimeError, match="returned HTTP 403"),
    ):
        mos_ru_ingestor._read_page(client, 123, "test-api-key", 0)
