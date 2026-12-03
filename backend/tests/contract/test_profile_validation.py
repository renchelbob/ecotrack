import pytest
from pydantic import ValidationError

from app.api.v1.auth_models import UpdateUserProfileRequest


@pytest.mark.parametrize(
    "avatar",
    [None, "fox_classic", "fox_leaf", "fox_glasses", "fox_crown", "https://example.org/a.png"],
)
def test_avatar_accepts_presets_https_and_null(avatar: str | None) -> None:
    assert UpdateUserProfileRequest(avatar_url=avatar).avatar_url == avatar


@pytest.mark.parametrize(
    "avatar",
    [
        "",
        "http://example.org/a.png",
        "javascript:alert(1)",
        "data:image/png;base64,abc",
        "//example.org/a.png",
        "../fox_classic",
        "fox/classic",
        "fox classic",
        "fox\nclassic",
        "https://",
        "https://?a=1",
        "a" * 129,
    ],
)
def test_avatar_rejects_unsafe_identifiers_and_urls(avatar: str) -> None:
    with pytest.raises(ValidationError):
        UpdateUserProfileRequest(avatar_url=avatar)
