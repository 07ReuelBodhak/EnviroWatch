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

    # Optional AI provider configuration (unused in TASK-002/003)
    GROQ_API_KEY: SecretStr | None = None
    GROQ_MODEL: str | None = None
    GROQ_VISION_MODEL: str | None = None


@lru_cache(maxsize=1)
def get_settings() -> Settings:
    """Return cached application settings."""
    return Settings()
