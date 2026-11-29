from collections import OrderedDict, deque
from math import ceil
from time import monotonic

from fastapi import Request
from starlette.types import ASGIApp, Receive, Scope, Send

from app.api.dependencies import bearer, verify_access_token
from app.api.errors import CatalogException, catalog_exception_handler
from app.config import Settings

WINDOW_SECONDS = 60
MAX_BUCKETS = 16_384


class RateLimitMiddleware:
    def __init__(self, app: ASGIApp) -> None:
        self.app = app
        self.buckets: OrderedDict[str, deque[float]] = OrderedDict()

    def retry_after(self, key: str, limit: int, now: float) -> int:
        cutoff = now - WINDOW_SECONDS
        while self.buckets:
            oldest_key = next(iter(self.buckets))
            if self.buckets[oldest_key][-1] > cutoff:
                break
            self.buckets.popitem(last=False)
        bucket = self.buckets.get(key)
        if bucket is None:
            if len(self.buckets) >= MAX_BUCKETS:
                oldest_bucket = next(iter(self.buckets.values()))
                return max(1, ceil(oldest_bucket[-1] - cutoff))
            bucket = deque[float]()
            self.buckets[key] = bucket
        while bucket and bucket[0] <= cutoff:
            bucket.popleft()
        if len(bucket) >= limit:
            return max(1, ceil(bucket[0] - cutoff))
        bucket.append(now)
        self.buckets.move_to_end(key)
        return 0

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http" or not scope["path"].startswith("/api/v1/"):
            await self.app(scope, receive, send)
            return
        request = Request(scope)
        settings: Settings = request.app.state.settings
        key = await self._quota_key(request)
        delay = self.retry_after(key, settings.rate_limit_requests_per_minute, monotonic())
        if delay:
            response = await catalog_exception_handler(
                request, CatalogException("RATE_LIMIT_EXCEEDED")
            )
            response.headers["Retry-After"] = str(delay)
            await response(scope, receive, send)
            return
        await self.app(scope, receive, send)

    async def _quota_key(self, request: Request) -> str:
        credentials = await bearer(request)
        if credentials is not None:
            try:
                session = await verify_access_token(request, credentials)
            except CatalogException:
                pass
            else:
                return f"user:{session.principal.user_id}"
        peer = request.client
        return f"ip:{peer.host if peer else 'unknown'}"
