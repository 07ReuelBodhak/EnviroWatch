"""Pydantic v2 API request and response contracts for /api/v1 endpoints."""

from datetime import datetime
from typing import Any, Literal
from uuid import UUID

from pydantic import BaseModel, Field, model_validator

from app.ai.schemas import AIAnalysisResultV1, AIAnalysisResultV2, HazardCategory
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
    avatar_url: str | None = None
    is_deleted: bool = False
    created_at: datetime


class AnalyzeReportResponse(BaseModel):
    """Response from POST /api/v1/reports/analyze."""

    report_id: UUID
    status: Literal["awaiting_user_review", "processing_failed"]
    analysis: AIAnalysisResultV2 | None = None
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
    request_human_review: bool = False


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
    analysis: AIAnalysisResultV1 | AIAnalysisResultV2 | None = None
    reportability: str | None = None
    hazard_certainty: str | None = None
    ai_confidence: str | None = None
    environmental_severity: str | None = None
    requires_human_review: bool = False
    author_display_label: str = "Community member"
    cluster_id: UUID | None = None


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
    remediation_status: str = "open"
    requires_reassessment: bool = False
    active_cleanup_project_id: UUID | None = None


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
    remediation_status: str = "open"
    requires_reassessment: bool = False
    active_cleanup_project_id: UUID | None = None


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


VerificationDecision = Literal["verified", "rejected", "needs_more_info"]
ParticipationType = Literal["paid", "volunteer_unpaid"]
CompensationStatus = Literal["not_applicable", "pending_payout", "paid_verified"]


class ReportVerifyRequest(BaseModel):
    """Request body for POST /api/v1/reports/{report_id}/verify."""

    decision: VerificationDecision
    inspection_notes: str | None = Field(default=None, max_length=2000)
    ngo_id: UUID | None = None


class ReportVerifyResponse(BaseModel):
    """Response from POST /api/v1/reports/{report_id}/verify."""

    report_id: UUID
    status: str
    decision: VerificationDecision
    cluster_id: UUID | None = None


class CleanupProjectCreateRequest(BaseModel):
    """Request body for POST /api/v1/cleanups."""

    cluster_id: UUID
    ngo_id: UUID
    title: str = Field(min_length=1, max_length=200)
    scheduled_start: datetime
    scheduled_end: datetime
    safety_requirements: str = Field(min_length=1, max_length=4000)
    participant_roles: list[dict[str, Any]] = Field(default_factory=list)
    budget_inr: float = Field(ge=0.0)

    @model_validator(mode="after")
    def _validate_schedule_window(self) -> "CleanupProjectCreateRequest":
        if self.scheduled_end <= self.scheduled_start:
            raise ValueError("scheduled_end must be after scheduled_start.")
        return self


class CleanupProjectResponse(BaseModel):
    """Public-safe NGO cleanup project DTO."""

    id: UUID
    cluster_id: UUID
    ngo_id: UUID
    ngo_name: str
    title: str
    public_location: PublicLocation
    scheduled_start: datetime
    scheduled_end: datetime
    safety_requirements: str
    participant_roles: list[dict[str, Any]]
    budget_inr: float
    funding_status: str
    project_status: str
    overlap_review_required: bool
    remediation_status: str
    user_is_original_reporter: bool = False
    created_at: datetime


class CleanupListResponse(BaseModel):
    """Response for GET /api/v1/cleanups."""

    data: list[CleanupProjectResponse]


class CleanupApplyRequest(BaseModel):
    """Request body for POST /api/v1/cleanups/{project_id}/apply."""

    role_name: str = Field(min_length=1, max_length=100)
    participation_type: ParticipationType


class CleanupApplicationResponse(BaseModel):
    """Response for cleanup application creation and decision endpoints."""

    id: UUID
    project_id: UUID
    user_id: UUID
    role_name: str
    participation_type: ParticipationType
    status: str
    is_original_reporter: bool
    cancelled_at: datetime | None = None
    created_at: datetime


class CleanupApplicationDecisionRequest(BaseModel):
    """Request body for PATCH /api/v1/cleanups/{project_id}/applications/{app_id}."""

    status: Literal["selected", "rejected"]


class CleanupAttendanceRequest(BaseModel):
    """Request body for POST /api/v1/cleanups/{project_id}/attendance."""

    application_id: UUID
    verified_hours: float = Field(ge=0.0)
    training_completed: bool
    training_code: str | None = Field(default=None, max_length=100)
    certificate_issued: bool
    compensation_status: CompensationStatus
    payout_amount_inr: float = Field(ge=0.0)
    payout_reference: str | None = Field(default=None, max_length=200)


class CleanupAttendanceResponse(BaseModel):
    """Response from POST /api/v1/cleanups/{project_id}/attendance."""

    id: UUID
    application_id: UUID
    project_id: UUID
    user_id: UUID
    verified_hours: float
    training_completed: bool
    training_code: str | None = None
    certificate_issued: bool
    verified_by_supervisor_id: UUID | None = None
    compensation_status: CompensationStatus
    payout_amount_inr: float
    payout_reference: str | None = None
    created_at: datetime


class CleanupCompleteRequest(BaseModel):
    """Request body for POST /api/v1/cleanups/{project_id}/complete."""

    completion_notes: str = Field(min_length=1, max_length=4000)
    waste_handover_summary: str = Field(min_length=1, max_length=4000)
    after_media_storage_path: str | None = Field(default=None, max_length=500)


class CleanupCompleteResponse(BaseModel):
    """Response from POST /api/v1/cleanups/{project_id}/complete."""

    project_id: UUID
    cluster_id: UUID
    project_status: str
    remediation_status: str
    requires_reassessment: bool


class NoShowAllegationCreateRequest(BaseModel):
    """Request body for POST /api/v1/cleanups/{project_id}/no-show."""

    application_id: UUID
    reason: str = Field(min_length=1, max_length=1000)
    evidence_summary: str = Field(min_length=1, max_length=2000)


class NoShowAllegationResponse(BaseModel):
    """Response for no-show allegation creation."""

    id: UUID
    application_id: UUID
    project_id: UUID
    user_id: UUID
    ngo_id: UUID
    reported_by: UUID
    reason: str
    evidence_summary: str
    status: str
    created_at: datetime


class NoShowDecisionRequest(BaseModel):
    """Request body for POST /api/v1/moderation/no-shows/{allegation_id}/decide."""

    decision: Literal["confirm", "reject"]


class AccountRestrictionSummary(BaseModel):
    """Summary of an account restriction created or overturned by moderation."""

    id: UUID
    user_id: UUID
    allegation_id: UUID | None = None
    violation_number: int
    reason: str
    restricted_from: datetime
    restricted_until: datetime
    manual_review_required: bool
    status: str


class NoShowDecisionResponse(BaseModel):
    """Response from POST /api/v1/moderation/no-shows/{allegation_id}/decide."""

    allegation_id: UUID
    status: str
    reviewed_by: UUID
    reviewed_at: datetime
    restriction: AccountRestrictionSummary | None = None


class RestrictionAppealCreateRequest(BaseModel):
    """Request body for POST /api/v1/restrictions/{restriction_id}/appeal."""

    appeal_reason: str = Field(min_length=1, max_length=2000)


class RestrictionAppealResponse(BaseModel):
    """Response from POST /api/v1/restrictions/{restriction_id}/appeal."""

    id: UUID
    restriction_id: UUID
    allegation_id: UUID | None = None
    user_id: UUID
    appeal_reason: str
    status: str
    created_at: datetime


class AppealDecisionRequest(BaseModel):
    """Request body for POST /api/v1/moderation/appeals/{appeal_id}/decide."""

    decision: Literal["approve", "reject"]
    reviewer_notes: str | None = Field(default=None, max_length=2000)


class AppealDecisionResponse(BaseModel):
    """Response from POST /api/v1/moderation/appeals/{appeal_id}/decide."""

    appeal_id: UUID
    restriction_id: UUID
    status: str
    restriction_status: str
    reviewed_by: UUID
    reviewed_at: datetime


class BadgeItemResponse(BaseModel):
    """Single badge with progress and earned status."""

    code: str
    category: Literal["reporting", "cleanup", "training"]
    title: str
    description: str
    milestone_count: int
    progress: int
    earned: bool
    earned_at: datetime | None = None


class ProfileStatsResponse(BaseModel):
    """Aggregated user participation statistics."""

    verified_reports_count: int
    completed_cleanups_count: int
    total_verified_hours: float
    earned_badges_count: int


class MyReportItemResponse(BaseModel):
    """Owner's report summary without exact coordinates or private storage keys."""

    id: UUID
    category: HazardCategory | None = None
    status: str
    reportability: str | None = None
    public_location: PublicLocation
    observed_at: datetime
    created_at: datetime
    cluster_id: UUID | None = None


class NgoHistoryItemResponse(BaseModel):
    """User's cleanup participation and attendance history item."""

    project_id: UUID
    project_title: str
    ngo_name: str
    project_status: str
    application_status: str
    participation_type: ParticipationType
    role_name: str
    verified_hours: float = 0.0
    training_completed: bool = False
    training_code: str | None = None
    certificate_issued: bool = False
    compensation_status: str | None = None
    payout_amount_inr: float = 0.0
    scheduled_start: datetime
    scheduled_end: datetime


class ActiveRestrictionResponse(BaseModel):
    """Active account restriction details shown on dashboard."""

    id: UUID
    violation_number: int
    reason: str
    restricted_from: datetime
    restricted_until: datetime
    manual_review_required: bool
    status: str
    appeal_status: str | None = None


class ProfileDashboardResponse(BaseModel):
    """Full user dashboard response for GET /api/v1/profile/dashboard."""

    profile: ProfileResponse
    stats: ProfileStatsResponse
    badges: list[BadgeItemResponse]
    my_reports: list[MyReportItemResponse]
    ngo_history: list[NgoHistoryItemResponse]
    active_restriction: ActiveRestrictionResponse | None = None


class AvatarUploadResponse(BaseModel):
    """Response from POST /api/v1/profile/avatar."""

    avatar_storage_path: str
    avatar_url: str | None = None


class AvatarDeleteResponse(BaseModel):
    """Response from DELETE /api/v1/profile/avatar."""

    deleted: bool


class AccountDeleteRequest(BaseModel):
    """Request body for POST /api/v1/profile/delete."""

    password: str = Field(min_length=1, max_length=256)
    confirmation: str

    @model_validator(mode="after")
    def _validate_confirmation(self) -> "AccountDeleteRequest":
        if self.confirmation != "DELETE":
            raise ValueError("confirmation must equal 'DELETE'.")
        return self


class AccountDeleteResponse(BaseModel):
    """Response from POST /api/v1/profile/delete."""

    user_id: UUID
    anonymized_username: str
    auth_deleted: bool
    avatar_deleted: bool
    deleted_at: datetime
    idempotent: bool = False
