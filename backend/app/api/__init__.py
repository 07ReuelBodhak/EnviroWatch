"""API package and shared FastAPI request-state dependency resolvers."""

from fastapi import Request

from app.core.config import Settings, get_settings
from app.core.errors import AppError
from app.services.report_repository import ReportRepository
from app.services.storage_service import AuthAdminService, SupabaseStorageService


def get_app_settings(request: Request) -> Settings:
    """Resolve application settings from app.state or cached defaults."""
    app_settings = getattr(request.app.state, "settings", None)
    return app_settings if isinstance(app_settings, Settings) else get_settings()


def get_report_repository(request: Request) -> ReportRepository:
    """Resolve ReportRepository from app.state override or asyncpg pool."""
    override = getattr(request.app.state, "report_repository", None)
    if override is not None:
        return override
    pool = getattr(request.app.state, "db_pool", None)
    return ReportRepository(pool)


def get_storage_service(request: Request) -> SupabaseStorageService:
    """Resolve SupabaseStorageService from app.state override or settings."""
    override = getattr(request.app.state, "storage_service", None)
    if override is not None:
        return override
    return SupabaseStorageService(get_app_settings(request))


def get_auth_admin_service(request: Request) -> AuthAdminService:
    """Resolve AuthAdminService from app.state override or settings."""
    override = getattr(request.app.state, "auth_admin_service", None)
    if override is not None:
        return override
    return AuthAdminService(get_app_settings(request))


def validate_bbox(
    min_lat: float,
    min_lng: float,
    max_lat: float,
    max_lng: float,
    max_span_degrees: float,
) -> None:
    """Validate bounded geographic viewport coordinates."""
    if not (-90.0 <= min_lat <= max_lat <= 90.0):
        raise AppError(
            code="VALIDATION_ERROR",
            message="Invalid latitude bounding box.",
            status_code=422,
        )
    if not (-180.0 <= min_lng <= max_lng <= 180.0):
        raise AppError(
            code="VALIDATION_ERROR",
            message="Invalid longitude bounding box.",
            status_code=422,
        )
    if (max_lat - min_lat) > max_span_degrees or (max_lng - min_lng) > max_span_degrees:
        raise AppError(
            code="VALIDATION_ERROR",
            message=f"Map viewport span must not exceed {max_span_degrees} degrees.",
            status_code=422,
        )
