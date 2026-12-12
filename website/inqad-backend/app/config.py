"""Environment-driven configuration. Development and production differ only by APP_ENV + values."""
from functools import lru_cache
from typing import List

from pydantic import field_validator, model_validator
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    app_env: str = "development"
    database_url: str = ""
    jwt_secret: str = ""
    jwt_algorithm: str = "HS256"
    access_token_minutes: int = 30
    refresh_token_days: int = 30
    web_session_hours: int = 12
    web_session_remember_days: int = 30
    medical_encryption_keys: str = ""
    otp_hmac_key: str = ""
    otp_ttl_minutes: int = 10
    otp_max_attempts: int = 5
    otp_resend_seconds: int = 60
    reset_token_minutes: int = 30
    max_failed_logins: int = 8
    lockout_minutes: int = 15

    cors_origins: str = "http://localhost:5173,http://127.0.0.1:5173,http://localhost:4173,http://127.0.0.1:4173"
    cookie_secure: bool = False
    cookie_samesite: str = "lax"
    cookie_domain: str = ""

    sms_provider: str = "console"
    twilio_account_sid: str = ""
    twilio_auth_token: str = ""
    twilio_from: str = ""
    email_provider: str = "console"
    smtp_host: str = ""
    smtp_port: int = 587
    smtp_user: str = ""
    smtp_password: str = ""
    email_from: str = "no-reply@inqad.dz"
    website_base_url: str = "http://localhost:5173"

    rescue_public_key: str = ""
    server_signing_key: str = ""
    sos_accept_expired: bool = False

    storage_backend: str = "db"
    upload_dir: str = "./uploads"
    max_upload_mb: int = 10

    default_country_code: str = "213"
    low_stock_below: int = 50

    @field_validator("app_env")
    @classmethod
    def _env(cls, v: str) -> str:
        v = v.lower()
        if v not in {"development", "production", "test"}:
            raise ValueError("APP_ENV must be development, production or test")
        return v

    @property
    def is_production(self) -> bool:
        return self.app_env == "production"

    @property
    def cors_list(self) -> List[str]:
        return [o.strip().rstrip("/") for o in self.cors_origins.split(",") if o.strip()]

    @property
    def db_url(self) -> str:
        url = self.database_url or ("sqlite:///./dev.db" if not self.is_production else "")
        # Neon hands out postgres:// or postgresql:// URLs; force the psycopg v3 driver.
        for prefix in ("postgres://", "postgresql://"):
            if url.startswith(prefix):
                url = "postgresql+psycopg://" + url[len(prefix):]
        return url

    @model_validator(mode="after")
    def _production_checks(self) -> "Settings":
        if self.is_production:
            missing = [
                n for n, v in {
                    "DATABASE_URL": self.database_url, "JWT_SECRET": self.jwt_secret,
                    "MEDICAL_ENCRYPTION_KEYS": self.medical_encryption_keys, "OTP_HMAC_KEY": self.otp_hmac_key,
                }.items() if not v
            ]
            if missing:
                raise ValueError(f"Missing required production settings: {', '.join(missing)}")
            if len(self.jwt_secret) < 32:
                raise ValueError("JWT_SECRET must be at least 32 characters")
            if self.sms_provider == "console" or self.email_provider == "console":
                raise ValueError("SMS_PROVIDER/EMAIL_PROVIDER cannot be 'console' in production")
            if not self.cookie_secure:
                raise ValueError("COOKIE_SECURE must be true in production")
            if "sqlite" in self.db_url:
                raise ValueError("SQLite is not allowed in production; use Neon PostgreSQL")
        return self


@lru_cache
def get_settings() -> Settings:
    return Settings()
