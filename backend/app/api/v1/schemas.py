"""Pydantic v2 API request and response contracts for /api/v1 endpoints."""

from datetime import datetime
from typing import Any, Literal
from uuid import UUID

from pydantic import BaseModel, Field

from app.ai.schemas import AIAnalysisResult, HazardCategory
from app.services.risk_service import RiskPriority

LocationSource = Literal["gps", "manual_approximate"]


class PublicLocation(BaseModel):
    """Generalized public coordinates safe for public API responses."""

    latitude: float
    longitude: float


class ProfileUpsertRequest(BaseModel):
    """Create or update the authenticated user's profile."""

    username: str = Field(min_length=3, max_length=32, pattern=r"^[a-zA-Z0-9_.-]+$")
    display_name: str | None = Field(default=None, max_length=100)


class ProfileResponse(BaseModel):
    """Public-safe user profile representation (no email)."""

    user_id: UUID
    username: str
    display_name: str | None = None
    created_at: datetime


class AnalyzeReportResponse(BaseModel):
    """Response from POST /api/v1/reports/analyze."""

    report_id: UUID
    status: Literal["awaiting_user_review", "processing_failed"]
    analysis: AIAnalysisResult | None = None
    error_code: str | None = None


class FinalizeReportRequest(BaseModel):
    """Request body for POST /api/v1/reports."""

    report_id: UUID
    idempotency_key: str = Field(min_length=1, max_length=128)
    category: HazardCategory
    user_description: str | None = Field(default=None, max_length=2000)
    latitude: float = Field(ge=-90.0, le=90.0)
    longitude: float = Field(ge=-180.0, le=180.0)
    location_source: LocationSource
    location_accuracy_m: float | None = Field(default=None, ge=0.0)
    observed_at: datetime


class UpdateReportRequest(BaseModel):
    """Owner-editable fields for PATCH /api/v1/reports/{report_id}."""

    category: HazardCategory | None = None
    user_description: str | None = Field(default=None, max_length=2000)
    latitude: float | None = Field(default=None, ge=-90.0, le=90.0)
    longitude: float | None = Field(default=None, ge=-180.0, le=180.0)
    location_source: LocationSource | None = None
    location_accuracy_m: float | None = Field(default=None, ge=0.0)
    observed_at: datetime | None = None


class FinalizeReportResponse(BaseModel):
    """Response from POST /api/v1/reports."""

    id: UUID
    status: str
    category: HazardCategory
    public_location: PublicLocation
    observed_at: datetime
    created_at: datetime
    cluster_id: UUID | None = None


class PublicReportDetail(BaseModel):
    """Public-safe report detail DTO (never exposes location_exact or storage_path)."""

    id: UUID
    category: HazardCategory
    user_description: str | None = None
    status: str
    public_location: PublicLocation
    observed_at: datetime
    created_at: datetime
    signed_image_url: str | None = None
    analysis: AIAnalysisResult | None = None


class OwnerReportDetail(PublicReportDetail):
    """Owner-only report detail DTO including exact location and draft metadata."""

    location_exact: PublicLocation
    location_source: LocationSource
    location_accuracy_m: float | None = None
    idempotency_key: str
    updated_at: datetime


class NearbyReportItem(BaseModel):
    """Public-safe report summary for nearby listing."""

    id: UUID
    category: HazardCategory
    status: str
    public_location: PublicLocation
    observed_at: datetime
    created_at: datetime


class NearbyReportsResponse(BaseModel):
    """Paginated response for GET /api/v1/reports/nearby."""

    data: list[NearbyReportItem]
    meta: dict[str, Any]


class MapReportFeature(BaseModel):
    """Public-safe individual report marker for map viewport."""

    id: UUID
    feature_type: Literal["report"] = "report"
    public_location: PublicLocation
    category: HazardCategory
    status: str
    observed_at: datetime


class MapHotspotFeature(BaseModel):
    """Public-safe inferred hotspot/risk-zone feature for map viewport."""

    id: UUID
    feature_type: Literal["hotspot"] = "hotspot"
    public_location: PublicLocation
    extent_radius_m: int
    priority: RiskPriority
    report_count: int
    categories: list[str]
    last_updated_at: datetime
    is_inferred_zone: Literal[True] = True


class MapFeaturesResponse(BaseModel):
    """Response for GET /api/v1/map/features."""

    data: list[MapHotspotFeature | MapReportFeature]
    meta: dict[str, Any]


class HotspotDetailResponse(BaseModel):
    """Public-safe hotspot detail DTO for GET /api/v1/hotspots/{hotspot_id}."""

    id: UUID
    status: str
    primary_category: HazardCategory
    public_location: PublicLocation
    extent_radius_m: int
    report_count: int
    distinct_user_count: int
    priority: RiskPriority
    rationale: str
    limitations: list[str]
    report_ids: list[UUID]
    started_at: datetime
    last_observed_at: datetime


class AlertItem(BaseModel):
    """In-app proximity alert item."""

    id: UUID
    cluster_id: UUID
    assessment_id: UUID
    title: str
    body: str
    status: Literal["unread", "read"]
    created_at: datetime
    read_at: datetime | None = None


class AlertsListResponse(BaseModel):
    """Response for GET /api/v1/alerts."""

    data: list[AlertItem]


class AlertPreferencesUpdateRequest(BaseModel):
    """Request body for PATCH /api/v1/alerts/preferences."""

    alerts_enabled: bool
    home_latitude: float | None = Field(default=None, ge=-90.0, le=90.0)
    home_longitude: float | None = Field(default=None, ge=-180.0, le=180.0)
    radius_m: int = Field(default=2000, gt=0, le=50000)
    categories: list[HazardCategory] = Field(default_factory=list)


class AlertPreferencesResponse(BaseModel):
    """Response for PATCH /api/v1/alerts/preferences."""

    user_id: UUID
    alerts_enabled: bool
    home_location_approx: PublicLocation | None = None
    radius_m: int
    categories: list[str]
    updated_at: datetime
