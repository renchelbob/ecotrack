import asyncio
import logging
import sys
from collections.abc import AsyncGenerator
from contextlib import asynccontextmanager, suppress
from typing import Literal

import asyncpg
from fastapi import FastAPI, Request
from fastapi.exception_handlers import http_exception_handler
from fastapi.exceptions import RequestValidationError
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse, Response
from pydantic import BaseModel, ConfigDict
from starlette.datastructures import MutableHeaders
from starlette.exceptions import HTTPException
from starlette.types import ASGIApp, Message, Receive, Scope, Send

from app.api.admin_routes import router as admin_router
from app.api.dependencies import database_connection, get_database_pool
from app.api.errors import (
    REQUEST_ID_HEADER,
    CatalogException,
    ErrorDetailItem,
    ErrorResponse,
    catalog_exception_handler,
    error_response,
    load_catalog,
    request_trace_id,
)
from app.api.media_routes import router as media_router
from app.api.rate_limit import RateLimitMiddleware
from app.api.v1.router import register_v1_routes
from app.config import PROJECT_ROOT, BrowserSettings, RuntimeSettings, load_settings
from app.infrastructure.db.idempotency import purge_expired_receipts

VERSION = "1.0.0"
logger = logging.getLogger(__name__)


async def clean_mutation_receipts(app: FastAPI) -> None:
    batch_size = 1000
    while True:
        deleted = 0
        try:
            async with database_connection(app) as connection:
                deleted = await purge_expired_receipts(connection, batch_size)
        except (CatalogException, asyncpg.PostgresError) as exc:
            logger.warning("Mutation receipt cleanup failed: %s", type(exc).__name__)
        await asyncio.sleep(1 if deleted == batch_size else 60)


@asynccontextmanager
async def lifespan(app: FastAPI) -> AsyncGenerator[None]:
    settings = load_settings()
    settings.validate_api_secrets()
    logging.basicConfig(level=settings.log_level)
    logging.getLogger("app").setLevel(settings.log_level)
    app.state.settings = settings
    app.state.error_catalog = load_catalog(PROJECT_ROOT / "contracts" / "error_catalog.json")
    app.state.browser_settings = BrowserSettings()
    app.state.pool_lock = asyncio.Lock()
    app.state.db_pool = None
    cleanup = asyncio.create_task(clean_mutation_receipts(app))
    try:
        yield
    finally:
        cleanup.cancel()
        with suppress(asyncio.CancelledError):
            await cleanup
        pool: asyncpg.Pool | None = app.state.db_pool
        if pool is not None:
            try:
                await asyncio.wait_for(pool.close(), timeout=5)
            except TimeoutError:
                pool.terminate()


class HealthStatusResponse(BaseModel):
    model_config = ConfigDict(extra="forbid", frozen=True)
    status: Literal["ok"]
    version: str
    python_runtime: str


class ReadinessStatusResponse(BaseModel):
    model_config = ConfigDict(extra="forbid", frozen=True)
    status: Literal["ready"]
    postgres_connected: bool
    postgis_version: str


production = RuntimeSettings().app_env == "production"
app = FastAPI(
    title="EcoTrack Backend API",
    version=VERSION,
    lifespan=lifespan,
    docs_url=None if production else "/docs",
    redoc_url=None if production else "/redoc",
    openapi_url=None if production else "/openapi.json",
)
app.add_exception_handler(CatalogException, catalog_exception_handler)
app.add_middleware(RateLimitMiddleware)


class ConfiguredCors:
    def __init__(self, app: ASGIApp) -> None:
        self.app = app
        self.middleware: CORSMiddleware | None = None
        self.settings: BrowserSettings | None = None

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        settings: BrowserSettings = scope["app"].state.browser_settings
        if self.middleware is None or settings is not self.settings:
            self.settings = settings
            self.middleware = CORSMiddleware(
                self.app,
                allow_origins=settings.cors_allowed_origins,
                allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE"],
                allow_headers=[
                    "Authorization",
                    "Content-Type",
                    "Idempotency-Key",
                    REQUEST_ID_HEADER,
                ],
                expose_headers=["Retry-After", REQUEST_ID_HEADER],
            )
        await self.middleware(scope, receive, send)


class RequestIdMiddleware:
    def __init__(self, app: ASGIApp) -> None:
        self.app = app

    async def __call__(self, scope: Scope, receive: Receive, send: Send) -> None:
        if scope["type"] != "http":
            await self.app(scope, receive, send)
            return
        trace_id = request_trace_id(Request(scope))

        async def send_with_request_id(message: Message) -> None:
            if message["type"] == "http.response.start":
                MutableHeaders(scope=message)[REQUEST_ID_HEADER] = trace_id
            await send(message)

        await self.app(scope, receive, send_with_request_id)


app.add_middleware(ConfiguredCors)
app.add_middleware(RequestIdMiddleware)
register_v1_routes(app)
app.include_router(media_router)
app.include_router(admin_router)


@app.exception_handler(RequestValidationError)
async def validation_error(request: Request, exc: RequestValidationError) -> JSONResponse:
    if any(item["loc"] == ("header", "Idempotency-Key") for item in exc.errors()):
        return await catalog_exception_handler(request, CatalogException("INVALID_IDEMPOTENCY_KEY"))
    for field, code in (
        ("formal_phone_e164", "INVALID_FORMAL_PHONE_E164"),
        ("confirmation_phrase", "FZ152_INVALID_CONFIRMATION_PHRASE"),
    ):
        if any(item["loc"] == ("body", field) for item in exc.errors()):
            return await catalog_exception_handler(request, CatalogException(code))
    details = [
        ErrorDetailItem(field=".".join(map(str, item["loc"])), issue=item["msg"])
        for item in exc.errors()
    ]
    return await catalog_exception_handler(request, CatalogException("VALIDATION_ERROR", details))


@app.exception_handler(HTTPException)
async def framework_http_error(request: Request, exc: HTTPException) -> Response:
    if exc.status_code == 400 and isinstance(exc.__cause__, UnicodeDecodeError):
        details = [ErrorDetailItem(field="body", issue="JSON body must be encoded as UTF-8")]
        return await catalog_exception_handler(
            request, CatalogException("VALIDATION_ERROR", details)
        )
    if exc.status_code == 404:
        return error_response(request, "ROUTE_NOT_FOUND", "Маршрут не найден", 404)
    if exc.status_code == 405:
        result = error_response(request, "METHOD_NOT_ALLOWED", "Метод не поддерживается", 405)
        result.headers.update(exc.headers or {})
        return result
    return await http_exception_handler(request, exc)


@app.exception_handler(Exception)
async def unexpected_error(request: Request, exc: Exception) -> JSONResponse:
    logger.error(
        "Unhandled request error: %s trace_id=%s", type(exc).__name__, request_trace_id(request)
    )
    return await catalog_exception_handler(request, CatalogException("INTERNAL_SERVER_ERROR"))


@app.get("/healthz", tags=["Health"], operation_id="getLivenessProbe")
async def healthz() -> HealthStatusResponse:
    return HealthStatusResponse(
        status="ok",
        version=VERSION,
        python_runtime=f"{sys.version_info.major}.{sys.version_info.minor}",
    )


@app.get(
    "/readyz",
    tags=["Health"],
    operation_id="getReadinessProbe",
    responses={503: {"model": ErrorResponse, "description": "Database or PostGIS check failed"}},
)
async def readyz(request: Request) -> ReadinessStatusResponse:
    try:
        async with asyncio.timeout(3):
            pool = await get_database_pool(request.app)
            async with pool.acquire() as connection:
                version: str | None = await connection.fetchval(
                    "SELECT extversion FROM pg_extension WHERE extname = 'postgis'"
                )
    except (OSError, TimeoutError, asyncpg.PostgresError, asyncpg.InterfaceError) as exc:
        raise CatalogException("DATABASE_UNAVAILABLE") from exc
    if version is None:
        raise CatalogException("POSTGIS_EXTENSION_UNAVAILABLE")
    return ReadinessStatusResponse(status="ready", postgres_connected=True, postgis_version=version)
