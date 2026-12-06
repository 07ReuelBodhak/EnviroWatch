"""Centralized application configuration for EnviroWatch."""

from functools import lru_cache
from typing import Literal

from pydantic import Field, SecretStr
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    """Application settings loaded from environment variables."""

    model_config = SettingsConfigDict(extra="ignore")

    # Centralized clustering and upload thresholds (D-007: no scattered constants)
    CLUSTER_RADIUS_METRES: int = Field(default=100, gt=0)
    CLUSTER_WINDOW_HOURS: int = Field(default=48, gt=0)
    HOTSPOT_MIN_REPORTS: int = Field(default=3, gt=0)
    HOTSPOT_MIN_DISTINCT_USERS: int = Field(default=2, gt=0)
    PUBLIC_LOCATION_GRID_METRES: int = Field(default=200, gt=0)  # initial configurable value, not a guaranteed privacy boundary
    ALERT_SUPPRESSION_HOURS: int = Field(default=24, gt=0)
    MAX_IMAGE_SIZE_BYTES: int = Field(default=5_242_880, gt=0)

    # Supabase Auth configuration (optional at boot so /health works without .env)
    SUPABASE_URL: str | None = None
    SUPABASE_JWT_SECRET: SecretStr | None = None
    SUPABASE_JWT_ALGORITHM: Literal["ES256", "RS256", "HS256"] = "ES256"
    SUPABASE_JWT_AUDIENCE: str = "authenticated"

    # Optional database configuration (Supavisor transaction pooler or direct Postgres)
    DATABASE_URL: SecretStr | None = None

    # Optional AI provider configuration
    GROQ_API_KEY: SecretStr | None = None
    GROQ_MODEL: str | None = None
    GROQ_VISION_MODEL: str | None = None
    GROQ_TIMEOUT_SECONDS: float = Field(default=15.0, gt=0)

    # Supabase private storage and client configuration
    SUPABASE_PUBLISHABLE_KEY: str | None = None
    SUPABASE_SECRET_KEY: SecretStr | None = None
    SUPABASE_STORAGE_BUCKET: str = "report-media"
    SIGNED_URL_TTL_SECONDS: int = Field(default=120, gt=0)

    # Map viewport, duplicate detection, and rate-limiting bounds
    MAX_MAP_SPAN_DEGREES: float = Field(default=10.0, gt=0)
    DUPLICATE_SAME_LOCATION_RADIUS_M: float = Field(default=150.0, gt=0)
    DUPLICATE_DISTANT_LOCATION_MIN_M: float = Field(default=1000.0, gt=0)
    DUPLICATE_WINDOW_DAYS: int = Field(default=30, gt=0)
    PHASH_EXACT_MAX_DISTANCE: int = Field(default=4, ge=0)
    PHASH_POSSIBLE_MAX_DISTANCE: int = Field(default=8, ge=0)
    ANALYZE_USER_RATE_LIMIT_PER_HOUR: int = Field(default=20, gt=0)
    FINGERPRINT_RESERVATION_TTL_SECONDS: int = Field(default=60, gt=0)

    # Optional CORS origins for deployed web clients (comma-separated, never `*`)
    ALLOWED_CORS_ORIGINS: str | None = None

    # Progressive temporary account restriction bounds (TASK-013, D-015)
    RESTRICTION_DAYS_1ST: int = Field(default=30, gt=0)
    RESTRICTION_DAYS_2ND: int = Field(default=60, gt=0)
    RESTRICTION_DAYS_3RD: int = Field(default=90, gt=0)
    RESTRICTION_ROLLING_MONTHS: int = Field(default=12, gt=0)


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    """Return cached application settings loaded from `.env` when present."""
    return Settings(_env_file=".env", _env_file_encoding="utf-8")
