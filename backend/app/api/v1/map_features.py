"""Map viewport features and hotspot detail endpoints under /api/v1."""

from datetime import datetime, timezone
from typing import get_args
from uuid import UUID

from fastapi import APIRouter, Depends, Query

from app.api import get_app_settings, get_report_repository, validate_bbox
from app.api.v1.schemas import (
    HotspotDetailResponse,
    MapFeaturesResponse,
    MapHotspotFeature,
    MapReportFeature,
    PublicLocation,
)
from app.ai.schemas import HazardCategory
from app.core.auth import get_current_user_id
from app.core.config import Settings
from app.core.errors import AppError
from app.services.report_repository import ReportRepository
from app.services.risk_service import RiskPriority

router = APIRouter(tags=["map"])

_ALLOWED_CATEGORIES = set(get_args(HazardCategory))
_ALLOWED_PRIORITIES = set(get_args(RiskPriority))


def _parse_csv_filter(raw: str | None, allowed: set[str], field_name: str) -> list[str] | None:
    if raw is None or not raw.strip():
        return None
    items = [part.strip() for part in raw.split(",") if part.strip()]
    if not items:
        return None
    invalid = [item for item in items if item not in allowed]
    if invalid:
        raise AppError(
            code="VALIDATION_ERROR",
            message=f"Invalid {field_name} filter value.",
            status_code=422,
        )
    return items


@router.get("/map/features", response_model=MapFeaturesResponse)
async def get_map_features(
    min_lat: float = Query(..., ge=-90.0, le=90.0),
    min_lng: float = Query(..., ge=-180.0, le=180.0),
    max_lat: float = Query(..., ge=-90.0, le=90.0),
    max_lng: float = Query(..., ge=-180.0, le=180.0),
    categories: str | None = Query(default=None),
    priorities: str | None = Query(default=None),
    hours: int | None = Query(default=None, gt=0, le=8760),
    limit: int = Query(default=100, ge=1, le=200),
    _: UUID = Depends(get_current_user_id),
    settings: Settings = Depends(get_app_settings),
    repo: ReportRepository = Depends(get_report_repository),
) -> MapFeaturesResponse:
    """Return persisted public-safe hotspot zones and report markers for a bounded viewport."""
    validate_bbox(min_lat, min_lng, max_lat, max_lng, settings.MAX_MAP_SPAN_DEGREES)
    parsed_categories = _parse_csv_filter(categories, _ALLOWED_CATEGORIES, "categories")
    parsed_priorities = _parse_csv_filter(priorities, _ALLOWED_PRIORITIES, "priorities")

    hotspots, reports = await repo.get_map_features(
        min_lat=min_lat,
        min_lng=min_lng,
        max_lat=max_lat,
        max_lng=max_lng,
        categories=parsed_categories,
        priorities=parsed_priorities,
        hours=hours,
        limit=limit,
    )

    features: list[MapHotspotFeature | MapReportFeature] = []
    for hs in hotspots:
        evidence = hs.get("evidence_json") or {}
        hs_categories = evidence.get("categories") or [hs["primary_category"]]
        features.append(
            MapHotspotFeature(
                id=hs["id"],
                public_location=PublicLocation(
                    latitude=float(hs["public_lat"]),
                    longitude=float(hs["public_lng"]),
                ),
                extent_radius_m=int(hs["extent_radius_m"]),
                priority=hs["priority"],
                report_count=int(hs["report_count"]),
                categories=list(hs_categories),
                last_updated_at=hs["updated_at"],
                remediation_status=hs.get("remediation_status") or "open",
                requires_reassessment=bool(hs.get("requires_reassessment", False)),
                active_cleanup_project_id=hs.get("active_cleanup_project_id"),
            )
        )

    for rep in reports:
        features.append(
            MapReportFeature(
                id=rep["id"],
                public_location=PublicLocation(
                    latitude=float(rep["public_lat"]),
                    longitude=float(rep["public_lng"]),
                ),
                category=rep["category"],
                status=rep["status"],
                observed_at=rep["observed_at"],
            )
        )

    return MapFeaturesResponse(
        data=features[:limit],
        meta={
            "generated_at": datetime.now(timezone.utc).isoformat(),
            "is_stale": False,
        },
    )


@router.get("/hotspots/{hotspot_id}", response_model=HotspotDetailResponse)
async def get_hotspot_detail(
    hotspot_id: UUID,
    _: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> HotspotDetailResponse:
    """Return public-safe hotspot detail with deterministic priority, rationale, and limitations."""
    detail = await repo.get_hotspot_detail(hotspot_id=hotspot_id)
    if detail is None:
        raise AppError(
            code="RESOURCE_NOT_FOUND",
            message="Hotspot not found.",
            status_code=404,
        )
    return HotspotDetailResponse(
        id=detail["id"],
        status=detail["status"],
        primary_category=detail["primary_category"],
        public_location=PublicLocation(
            latitude=float(detail["public_lat"]),
            longitude=float(detail["public_lng"]),
        ),
        extent_radius_m=int(detail["extent_radius_m"]),
        report_count=int(detail["report_count"]),
        distinct_user_count=int(detail["distinct_user_count"]),
        priority=detail["priority"],
        rationale=detail["rationale"],
        limitations=list(detail["limitations"]),
        report_ids=list(detail["report_ids"]),
        started_at=detail["started_at"],
        last_observed_at=detail["last_observed_at"],
        remediation_status=detail.get("remediation_status") or "open",
        requires_reassessment=bool(detail.get("requires_reassessment", False)),
        active_cleanup_project_id=detail.get("active_cleanup_project_id"),
    )
