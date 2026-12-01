import httpx
from pydantic import BaseModel, Field, ValidationError

from app.api.errors import CatalogException
from app.config import Settings
from app.infrastructure.oauth.yandex_provider import OAuthIdentity

VK_ID_URL = "https://id.vk.ru/oauth2"


class VKToken(BaseModel):
    access_token: str = Field(min_length=1, repr=False)
    state: str


class VKUser(BaseModel):
    user_id: int = Field(gt=0)
    first_name: str = ""
    last_name: str = ""
    email: str | None = Field(default=None, max_length=254)
    avatar: str | None = None


class VKUserInfo(BaseModel):
    user: VKUser


def _check_response(response: httpx.Response) -> None:
    if response.status_code >= 500 or response.status_code == 429:
        raise CatalogException("OAUTH_PROVIDER_UNAVAILABLE")
    if not response.is_success or "error" in response.json():
        raise CatalogException("OAUTH_CODE_EXCHANGE_FAILED")


async def exchange_vk_code(
    settings: Settings, authorization_code: str, verifier: str, *, device_id: str, state: str
) -> OAuthIdentity:
    client_id = settings.vk_oauth_client_id
    if not client_id or client_id.startswith("mock_"):
        raise CatalogException("OAUTH_PROVIDER_UNAVAILABLE")
    if not device_id or not state:
        raise CatalogException("OAUTH_PKCE_VERIFICATION_FAILED")
    try:
        async with httpx.AsyncClient(timeout=5.0, follow_redirects=False) as client:
            response = await client.post(
                f"{VK_ID_URL}/auth",
                params={
                    "grant_type": "authorization_code",
                    "client_id": client_id,
                    "redirect_uri": settings.vk_oauth_redirect_uri,
                    "code_verifier": verifier,
                    "device_id": device_id,
                    "state": state,
                },
                data={"code": authorization_code},
            )
            _check_response(response)
            token = VKToken.model_validate_json(response.content)
            if token.state != state:
                raise CatalogException("OAUTH_PKCE_VERIFICATION_FAILED")
            response = await client.post(
                f"{VK_ID_URL}/user_info",
                params={"client_id": client_id},
                data={"access_token": token.access_token},
            )
            _check_response(response)
            profile = VKUserInfo.model_validate_json(response.content).user
    except (httpx.RequestError, ValidationError, ValueError) as exc:
        raise CatalogException("OAUTH_PROVIDER_UNAVAILABLE") from exc

    name = f"{profile.first_name} {profile.last_name}".strip()[:80].strip()
    avatar = profile.avatar if profile.avatar and profile.avatar.startswith("https://") else None
    return OAuthIdentity(
        str(profile.user_id), name or "Пользователь EcoTrack", profile.email, avatar
    )
