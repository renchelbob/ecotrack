import json
import re
from datetime import UTC, datetime
from pathlib import Path
from uuid import uuid4

from fastapi import Request
from fastapi.responses import JSONResponse
from pydantic import BaseModel, ConfigDict

REQUEST_ID_HEADER = "X-Request-Id"


def request_trace_id(request: Request) -> str:
    trace_id: str | None = getattr(request.state, "trace_id", None)
    if trace_id is None:
        supplied = request.headers.get(REQUEST_ID_HEADER, "")
        trace_id = supplied if re.fullmatch(r"[A-Za-z0-9._-]{1,64}", supplied) else str(uuid4())
        request.state.trace_id = trace_id
    return trace_id


class ErrorDetailItem(BaseModel):
    model_config = ConfigDict(extra="forbid", frozen=True)
    field: str
    issue: str


class ErrorResponse(BaseModel):
    model_config = ConfigDict(extra="forbid", frozen=True)
    error_code: str
    message: str
    details: list[ErrorDetailItem]
    trace_id: str
    timestamp: datetime


class CatalogEntry(BaseModel):
    http_status: int
    ui_message_ru: str


class ErrorCatalog(BaseModel):
    errors: dict[str, CatalogEntry]


def load_catalog(path: Path) -> ErrorCatalog:
    return ErrorCatalog.model_validate(json.loads(path.read_text(encoding="utf-8")))


class CatalogException(Exception):
    def __init__(self, code: str, details: list[ErrorDetailItem] | None = None) -> None:
        super().__init__(code)
        self.code = code
        self.details = details if details is not None else []


async def catalog_exception_handler(request: Request, exc: Exception) -> JSONResponse:
    if not isinstance(exc, CatalogException):
        raise exc
    catalog: ErrorCatalog = request.app.state.error_catalog
    entry = catalog.errors[exc.code]
    return error_response(request, exc.code, entry.ui_message_ru, entry.http_status, exc.details)


def error_response(
    request: Request,
    code: str,
    message: str,
    status: int,
    details: list[ErrorDetailItem] | None = None,
) -> JSONResponse:
    payload = ErrorResponse(
        error_code=code,
        message=message,
        details=details or [],
        trace_id=request_trace_id(request),
        timestamp=datetime.now(UTC),
    )
    return JSONResponse(
        payload.model_dump(mode="json"),
        status_code=status,
        headers={REQUEST_ID_HEADER: payload.trace_id},
    )
