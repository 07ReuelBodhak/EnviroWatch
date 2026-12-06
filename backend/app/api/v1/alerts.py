"""In-app alert inbox and opt-in preference endpoints under /api/v1."""

from datetime import datetime, timezone
from uuid import UUID

from fastapi import APIRouter, Depends, Query

from app.api import get_app_settings, get_report_repository
from app.api.v1.schemas import (
    AlertItem,
    AlertPreferencesResponse,
    AlertPreferencesUpdateRequest,
    AlertsListResponse,
    PublicLocation,
)
from app.core.auth import get_current_user_id
from app.core.config import Settings
from app.core.errors import AppError
from app.services.report_repository import ReportRepository

router = APIRouter(tags=["alerts"])


@router.get("/alerts", response_model=AlertsListResponse)
async def list_alerts(
    limit: int = Query(default=50, ge=1, le=200),
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> AlertsListResponse:
    """Retrieve the authenticated user's in-app alert inbox."""
    rows = await repo.list_user_alerts(user_id=user_id, limit=limit)
    return AlertsListResponse(data=[AlertItem(**row) for row in rows])


@router.patch("/alerts/{alert_id}/read", response_model=AlertItem)
async def mark_alert_read(
    alert_id: UUID,
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> AlertItem:
    """Mark an owner-scoped in-app alert as read."""
    row = await repo.mark_alert_read(alert_id=alert_id, user_id=user_id)
    if row is None:
        raise AppError(
            code="RESOURCE_NOT_FOUND",
            message="Alert not found.",
            status_code=404,
        )
    return AlertItem(**row)


def _to_preferences_response(row: dict) -> AlertPreferencesResponse:
    approx_loc = (
        PublicLocation(latitude=float(row["approx_lat"]), longitude=float(row["approx_lng"]))
        if row.get("approx_lat") is not None and row.get("approx_lng") is not None
        else None
    )
    return AlertPreferencesResponse(
        user_id=row["user_id"],
        alerts_enabled=row["alerts_enabled"],
        home_location_approx=approx_loc,
        radius_m=row["radius_m"],
        categories=row["categories"],
        updated_at=row["updated_at"],
    )


@router.get("/alerts/preferences", response_model=AlertPreferencesResponse)
async def get_alert_preferences(
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> AlertPreferencesResponse:
    """Retrieve the authenticated user's opt-in proximity alert preferences."""
    row = await repo.get_alert_preferences(user_id)
    if row is None:
        return AlertPreferencesResponse(
            user_id=user_id,
            alerts_enabled=False,
            home_location_approx=None,
            radius_m=2000,
            categories=[],
            updated_at=datetime.now(timezone.utc),
        )
    return _to_preferences_response(row)


@router.patch("/alerts/preferences", response_model=AlertPreferencesResponse)
async def update_alert_preferences(
    body: AlertPreferencesUpdateRequest,
    user_id: UUID = Depends(get_current_user_id),
    settings: Settings = Depends(get_app_settings),
    repo: ReportRepository = Depends(get_report_repository),
) -> AlertPreferencesResponse:
    """Update opt-in proximity alert preferences with generalized home coordinates."""
    row = await repo.upsert_alert_preferences(
        user_id=user_id,
        alerts_enabled=body.alerts_enabled,
        home_latitude=body.home_latitude,
        home_longitude=body.home_longitude,
        radius_m=body.radius_m,
        categories=list(body.categories),
        settings=settings,
    )
    return _to_preferences_response(row)
