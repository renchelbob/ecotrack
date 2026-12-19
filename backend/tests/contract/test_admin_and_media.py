import io

import pytest
from fastapi.testclient import TestClient
from PIL import Image

from app.application.media_service import encode_logo_webp, normalize_media_key
from app.main import app


@pytest.fixture(autouse=True)
def configure_secrets(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.setenv("DATABASE_URL", "postgresql://invalid:invalid@127.0.0.1:1/invalid")
    monkeypatch.setenv("JWT_SECRET_KEY", "j" * 32)
    monkeypatch.setenv("FZ152_DELETION_HMAC_SECRET", "h" * 32)


def test_normalize_media_key_produces_safe_webp_slug() -> None:
    assert normalize_media_key("VkusVill Logo.PNG") == "vkusvill-logo.webp"
    assert normalize_media_key("5ka_icon.jpg") == "5ka_icon.webp"
    with pytest.raises(ValueError, match="Latin"):
        normalize_media_key("!!!")


async def test_encode_logo_webp_outputs_square_256_webp() -> None:
    raw = io.BytesIO()
    Image.new("RGB", (120, 80), (21, 128, 61)).save(raw, format="PNG")
    encoded = await encode_logo_webp(raw.getvalue())
    with Image.open(io.BytesIO(encoded)) as out:
        assert out.format == "WEBP"
        assert out.size == (256, 256)


def test_admin_requires_configuration_and_basic_auth(monkeypatch: pytest.MonkeyPatch) -> None:
    monkeypatch.delenv("ADMIN_PASSWORD", raising=False)
    with TestClient(app) as client:
        assert client.get("/admin").status_code == 503

    monkeypatch.setenv("ADMIN_USERNAME", "admin")
    monkeypatch.setenv("ADMIN_PASSWORD", "secret-pass-123")
    with TestClient(app) as client:
        unauth = client.get("/admin")
        assert unauth.status_code == 401
        assert "Basic" in unauth.headers.get("WWW-Authenticate", "")
        wrong = client.get("/admin", auth=("admin", "wrong-pass"))
        assert wrong.status_code == 401
