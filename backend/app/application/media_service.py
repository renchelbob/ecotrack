import asyncio
import hashlib
import io
import re
from collections.abc import Callable
from dataclasses import dataclass
from typing import cast

import asyncpg
from PIL import Image, UnidentifiedImageError

MEDIA_KEY_RE = re.compile(r"^[a-z0-9][a-z0-9._-]{0,119}$")
MAX_UPLOAD_BYTES = 5 * 1024 * 1024
LOGO_SIZE = 256
WEBP_CONTENT_TYPE = "image/webp"


@dataclass(frozen=True)
class MediaRecord:
    key: str
    content_type: str
    data: bytes
    size_bytes: int
    etag: str


@dataclass(frozen=True)
class MediaSummary:
    key: str
    content_type: str
    size_bytes: int


def is_valid_media_key(key: str) -> bool:
    return bool(MEDIA_KEY_RE.fullmatch(key))


def normalize_media_key(raw: str) -> str:
    stem = raw.strip().lower().rsplit(".", 1)[0]
    cleaned = re.sub(r"[^a-z0-9_-]+", "-", stem).strip("-_")
    if not cleaned:
        raise ValueError("Media key must contain Latin letters or digits")
    key = f"{cleaned[:110]}.webp"
    if not is_valid_media_key(key):
        raise ValueError("Invalid media key")
    return key


def _convert_square_webp(raw_bytes: bytes) -> bytes:
    if not raw_bytes or len(raw_bytes) > MAX_UPLOAD_BYTES:
        raise ValueError("Image size must be between 1 byte and 5 MB")
    try:
        with Image.open(io.BytesIO(raw_bytes)) as opened:
            rgba = opened.convert("RGBA")
            side = max(rgba.width, rgba.height)
            canvas = Image.new("RGBA", (side, side), (255, 255, 255, 0))
            canvas.paste(rgba, ((side - rgba.width) // 2, (side - rgba.height) // 2), rgba)
            resize_fn = cast(
                Callable[[tuple[int, int], int], Image.Image],
                canvas.resize,
            )
            resized = resize_fn((LOGO_SIZE, LOGO_SIZE), int(Image.Resampling.LANCZOS))
            buffer = io.BytesIO()
            resized.save(buffer, format="WEBP", quality=86, method=6)
            return buffer.getvalue()
    except (UnidentifiedImageError, OSError, ValueError) as exc:
        raise ValueError("Unsupported or corrupted image file") from exc


async def encode_logo_webp(raw_bytes: bytes) -> bytes:
    return await asyncio.to_thread(_convert_square_webp, raw_bytes)


async def upsert_media(
    connection: asyncpg.Connection, key: str, data: bytes, content_type: str = WEBP_CONTENT_TYPE
) -> str:
    if not is_valid_media_key(key):
        raise ValueError("Invalid media key")
    await connection.execute(
        """
        INSERT INTO shop_media (key, content_type, data, size_bytes, updated_at)
        VALUES ($1, $2, $3, $4, NOW())
        ON CONFLICT (key) DO UPDATE
        SET content_type = EXCLUDED.content_type,
            data = EXCLUDED.data,
            size_bytes = EXCLUDED.size_bytes,
            updated_at = NOW()
        """,
        key,
        content_type,
        data,
        len(data),
    )
    return f"/media/{key}"


async def load_media(connection: asyncpg.Connection, key: str) -> MediaRecord | None:
    if not is_valid_media_key(key):
        return None
    row = await connection.fetchrow(
        "SELECT key, content_type, data, size_bytes FROM shop_media WHERE key = $1",
        key,
    )
    if row is None:
        return None
    payload = bytes(row["data"])
    digest = hashlib.sha256(payload).hexdigest()[:20]
    return MediaRecord(
        key=str(row["key"]),
        content_type=str(row["content_type"]),
        data=payload,
        size_bytes=int(row["size_bytes"]),
        etag=f'"{digest}"',
    )


async def list_media(connection: asyncpg.Connection) -> list[MediaSummary]:
    rows = await connection.fetch(
        "SELECT key, content_type, size_bytes FROM shop_media ORDER BY key"
    )
    return [
        MediaSummary(
            key=str(row["key"]),
            content_type=str(row["content_type"]),
            size_bytes=int(row["size_bytes"]),
        )
        for row in rows
    ]


async def delete_media(connection: asyncpg.Connection, key: str) -> bool:
    if not is_valid_media_key(key):
        return False
    status = await connection.execute("DELETE FROM shop_media WHERE key = $1", key)
    return status == "DELETE 1"
