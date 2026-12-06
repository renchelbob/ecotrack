from fastapi import APIRouter, HTTPException, Request
from fastapi.responses import Response

from app.api.dependencies import Db
from app.application import media_service

router = APIRouter(include_in_schema=False)


@router.get("/media/{key}")
async def get_media_asset(key: str, request: Request, connection: Db) -> Response:
    record = await media_service.load_media(connection, key)
    if record is None:
        raise HTTPException(status_code=404, detail="Media asset not found")
    headers = {
        "Cache-Control": "public, max-age=86400",
        "ETag": record.etag,
    }
    if request.headers.get("if-none-match") == record.etag:
        return Response(status_code=304, headers=headers)
    return Response(content=record.data, media_type=record.content_type, headers=headers)
