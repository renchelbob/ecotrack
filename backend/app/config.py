from pathlib import Path
from typing import Literal

from pydantic import Field, SecretStr, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict

APP_ROOT = Path(__file__).resolve().parents[1]
PROJECT_ROOT = APP_ROOT.parent if APP_ROOT.name == "backend" else APP_ROOT


class BrowserSettings(BaseSettings):
    model_config = SettingsConfigDict(env_file=PROJECT_ROOT / ".env", extra="ignore")

    cors_allowed_origins: list[str] = Field(default_factory=list)


class RuntimeSettings(BaseSettings):
    model_config = SettingsConfigDict(env_file=PROJECT_ROOT / ".env", extra="ignore")

    app_env: Literal["development", "test", "staging", "production"] = "development"
    log_level: Literal["DEBUG", "INFO", "WARNING", "ERROR", "CRITICAL"] = "INFO"


class Settings(RuntimeSettings):
    database_url: str
    db_pool_min_size: int = Field(default=4, ge=0)
    db_pool_max_size: int = Field(default=16, ge=1)
    rate_limit_requests_per_minute: int = Field(default=120, gt=0)
    jwt_secret_key: SecretStr | None = None
    jwt_access_token_ttl_seconds: int = Field(default=900, ge=60, le=3600)
    jwt_refresh_token_ttl_days: int = Field(default=30, ge=1, le=90)
    fz152_deletion_hmac_secret: SecretStr | None = None
    academic_lab_allow_google_oauth: bool = False
    google_oauth_client_id: str = ""
    google_oauth_client_secret: SecretStr | None = None
    google_oauth_redirect_uri: str = "ecotrack://auth/callback"
    push_provider_backend: Literal["noop", "fcm"] = "noop"
    fcm_service_account_json_path: Path = Path("/app/secrets/fcm-service-account.json")
    data_mos_ru_api_key: SecretStr | None = None
    yandex_oauth_client_id: str = ""
    yandex_oauth_client_secret: SecretStr | None = None
    yandex_oauth_redirect_uri: str = "ecotrack://auth/callback"
    vk_oauth_client_id: str = ""
    vk_oauth_redirect_uri: str = "ecotrack://auth/callback"
    admin_username: str = "admin"
    admin_password: SecretStr | None = None

    @model_validator(mode="after")
    def validate_runtime_settings(self) -> Settings:
        if self.db_pool_min_size > self.db_pool_max_size:
            raise ValueError("DB_POOL_MIN_SIZE must be <= DB_POOL_MAX_SIZE")
        if self.app_env == "production":
            self.academic_lab_allow_google_oauth = False
        return self

    def validate_api_secrets(self) -> None:
        for name, secret in (
            ("JWT_SECRET_KEY", self.jwt_secret_key),
            ("FZ152_DELETION_HMAC_SECRET", self.fz152_deletion_hmac_secret),
        ):
            if secret is None or len(secret.get_secret_value().encode()) < 32:
                raise ValueError(f"{name} must be at least 32 bytes")


def load_settings() -> Settings:
    return Settings.model_validate({})
