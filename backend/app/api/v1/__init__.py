from app.api.errors import ErrorResponse

API_PREFIX = "/api/v1"
RATE_LIMIT_RESPONSE: dict[int | str, dict[str, type[ErrorResponse]]] = {
    429: {"model": ErrorResponse},
}
