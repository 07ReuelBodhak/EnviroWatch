"""Report analysis, submission, detail, and nearby listing endpoints under /api/v1."""

from datetime import datetime, timezone
import math
from typing import Any
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, File, Form, Query, UploadFile
from fastapi.responses import JSONResponse

from app.ai.image_fingerprint import (
    DuplicateThresholds,
    compute_image_fingerprint,
    evaluate_duplicate_match,
)
from app.ai.image_sanitizer import (
    ImageTooLargeError,
    UnsupportedImageError,
    sanitize_upload_file,
)
from app.ai.schemas import (
    AIAnalysisResultV1,
    AIAnalysisResultV2,
    parse_ai_analysis_result,
)
from app.ai.workflow import run_vision_analysis
from app.api import (
    get_app_settings,
    get_report_repository,
    get_storage_service,
    validate_bbox,
)
from app.api.v1.schemas import (
    AnalyzeReportResponse,
    FinalizeReportRequest,
    FinalizeReportResponse,
    LocationSource,
    NearbyReportItem,
    NearbyReportsResponse,
    OwnerReportDetail,
    PublicLocation,
    PublicReportDetail,
    ReportVerifyRequest,
    ReportVerifyResponse,
    UpdateReportRequest,
)
from app.core.auth import get_current_user_id
from app.core.config import Settings
from app.core.errors import AppError
from app.services.report_repository import ReportRepository
from app.services.storage_service import SupabaseStorageService

router = APIRouter(tags=["reports"])

_MIME_TO_EXT: dict[str, str] = {
    "image/jpeg": "jpg",
    "image/png": "png",
    "image/webp": "webp",
}

_PROMPT_VERSION = "1"


def _parse_analysis(detail: dict[str, Any]) -> AIAnalysisResultV1 | AIAnalysisResultV2 | None:
    raw = detail.get("result_json")
    if not isinstance(raw, dict) or detail.get("classification_status") == "failed":
        return None
    try:
        return parse_ai_analysis_result(raw)
    except ValueError:
        return None


def _build_owner_detail(
    detail: dict[str, Any],
    signed_image_url: str | None,
) -> OwnerReportDetail:
    return OwnerReportDetail(
        id=detail["id"],
        category=detail["category"],
        user_description=detail.get("user_description"),
        status=detail["status"],
        public_location=PublicLocation(
            latitude=float(detail["public_lat"]),
            longitude=float(detail["public_lng"]),
        ),
        observed_at=detail["observed_at"],
        created_at=detail["created_at"],
        signed_image_url=signed_image_url,
        analysis=_parse_analysis(detail),
        reportability=detail.get("reportability"),
        hazard_certainty=detail.get("hazard_certainty"),
        ai_confidence=detail.get("ai_confidence"),
        environmental_severity=detail.get("environmental_severity"),
        requires_human_review=bool(detail.get("requires_human_review", False)),
        author_display_label=detail.get("author_display_label") or "Community member",
        cluster_id=detail.get("cluster_id"),
        location_exact=PublicLocation(
            latitude=float(detail["exact_lat"]),
            longitude=float(detail["exact_lng"]),
        ),
        location_source=detail["location_source"],
        location_accuracy_m=detail.get("location_accuracy_m"),
        idempotency_key=detail["idempotency_key"],
        updated_at=detail["updated_at"],
    )


@router.post("/reports/analyze", response_model=AnalyzeReportResponse)
async def analyze_report(
    image: UploadFile = File(...),
    latitude: float = Form(..., ge=-90.0, le=90.0),
    longitude: float = Form(..., ge=-180.0, le=180.0),
    location_source: LocationSource = Form(...),
    location_accuracy_m: float | None = Form(default=None, ge=0.0),
    observed_at: datetime = Form(...),
    idempotency_key: str = Form(..., min_length=1, max_length=128),
    user_id: UUID = Depends(get_current_user_id),
    settings: Settings = Depends(get_app_settings),
    repo: ReportRepository = Depends(get_report_repository),
    storage: SupabaseStorageService = Depends(get_storage_service),
) -> AnalyzeReportResponse | JSONResponse:
    """Validate/sanitize uploaded image, enforce duplicate protection, and run AI vision."""
    await repo.ensure_user_not_restricted(user_id=user_id, blocked_action="report_analyze")

    recent_count = await repo.count_recent_user_analyses(user_id=user_id, window_hours=1)
    if recent_count >= settings.ANALYZE_USER_RATE_LIMIT_PER_HOUR:
        raise AppError(
            code="RATE_LIMITED",
            message="Hourly report analysis limit reached. Please try again later.",
            status_code=429,
        )

    try:
        sanitized = await sanitize_upload_file(
            image,
            max_bytes=settings.MAX_IMAGE_SIZE_BYTES,
        )
    except ImageTooLargeError as exc:
        raise AppError(
            code="IMAGE_TOO_LARGE",
            message=str(exc),
            status_code=413,
        ) from exc
    except UnsupportedImageError as exc:
        raise AppError(
            code="IMAGE_TYPE_UNSUPPORTED",
            message=str(exc),
            status_code=415,
        ) from exc

    fingerprint = compute_image_fingerprint(sanitized.image_rgb, sanitized.original_sha256)
    reservation_key = fingerprint.canonical_pixel_sha256
    acquired = await repo.acquire_fingerprint_reservation(
        fingerprint_key=reservation_key,
        user_id=user_id,
        ttl_seconds=settings.FINGERPRINT_RESERVATION_TTL_SECONDS,
    )
    if not acquired:
        raise AppError(
            code="DUPLICATE_REPORT",
            message="An identical image upload is already being processed.",
            status_code=409,
        )

    try:
        existing = await repo.fetch_recent_fingerprints(
            window_days=settings.DUPLICATE_WINDOW_DAYS
        )
        thresholds = DuplicateThresholds(
            phash_exact_max_distance=settings.PHASH_EXACT_MAX_DISTANCE,
            phash_possible_max_distance=settings.PHASH_POSSIBLE_MAX_DISTANCE,
            same_location_radius_m=settings.DUPLICATE_SAME_LOCATION_RADIUS_M,
            distant_location_min_m=settings.DUPLICATE_DISTANT_LOCATION_MIN_M,
        )
        match = evaluate_duplicate_match(
            fingerprint,
            existing,
            latitude_exact=latitude,
            longitude_exact=longitude,
            thresholds=thresholds,
        )
        if match.status != "UNIQUE":
            details: dict[str, Any] = {}
            if match.matched_report_id is not None:
                details["matched_report_id"] = match.matched_report_id
            if match.matched_public_location is not None:
                details["matched_public_location"] = {
                    "latitude": match.matched_public_location.latitude,
                    "longitude": match.matched_public_location.longitude,
                }
            raise AppError(
                code=match.status,
                message=match.reason,
                status_code=409,
                details=details,
            )

        report_id = uuid4()
        ext = _MIME_TO_EXT.get(sanitized.mime_type, "jpg")
        storage_path = f"reports/{user_id}/{report_id}.{ext}"
        await storage.upload_private_image(
            storage_path=storage_path,
            content=sanitized.sanitized_bytes,
            mime_type=sanitized.mime_type,
        )

        vision_state = await run_vision_analysis(
            sanitized.sanitized_bytes,
            sanitized.mime_type,
            timeout_seconds=settings.GROQ_TIMEOUT_SECONDS,
        )
        if vision_state.get("status") == "ai_quota_exhausted":
            headers: dict[str, str] = {}
            retry_after = vision_state.get("retry_after_seconds")
            if retry_after is not None and retry_after >= 0:
                headers["Retry-After"] = str(max(1, math.ceil(retry_after)))
            return JSONResponse(
                status_code=429,
                headers=headers,
                content={
                    "error": {
                        "code": "AI_QUOTA_EXHAUSTED",
                        "message": "AI analysis quota is temporarily exhausted. Please retry shortly.",
                        "details": {},
                    }
                },
            )

        analysis: AIAnalysisResultV2 | None = vision_state.get("analysis")
        if vision_state.get("status") == "completed" and analysis is not None:
            draft_status = "awaiting_user_review"
            classification_status = analysis.classification_status
            analysis_payload = analysis.model_dump(mode="json")
            reportability = analysis.reportability
            hazard_certainty = analysis.hazard_certainty
            ai_confidence = analysis.ai_confidence
            environmental_severity = analysis.environmental_severity
            requires_human_review = analysis.requires_human_review
            error_code = None
        else:
            draft_status = "processing_failed"
            classification_status = "failed"
            error_code = vision_state.get("error_code") or "AI_PROVIDER_UNAVAILABLE"
            analysis_payload = {"error_code": error_code}
            reportability = None
            hazard_certainty = None
            ai_confidence = None
            environmental_severity = None
            requires_human_review = False

        persisted = await repo.create_analyzed_draft(
            report_id=report_id,
            user_id=user_id,
            idempotency_key=idempotency_key,
            latitude=latitude,
            longitude=longitude,
            location_source=location_source,
            location_accuracy_m=location_accuracy_m,
            observed_at=observed_at,
            storage_path=storage_path,
            mime_type=sanitized.mime_type,
            file_size_bytes=len(sanitized.sanitized_bytes),
            fingerprint=fingerprint,
            status=draft_status,
            model_id=settings.GROQ_VISION_MODEL or "unconfigured",
            prompt_version=_PROMPT_VERSION,
            classification_status=classification_status,
            analysis_payload=analysis_payload,
            reportability=reportability,
            hazard_certainty=hazard_certainty,
            ai_confidence=ai_confidence,
            environmental_severity=environmental_severity,
            requires_human_review=requires_human_review,
            settings=settings,
        )
        return AnalyzeReportResponse(
            report_id=persisted["report_id"],
            status=persisted["status"],
            analysis=analysis,
            error_code=error_code,
        )
    finally:
        await repo.release_fingerprint_reservation(
            fingerprint_key=reservation_key,
            user_id=user_id,
        )


@router.post("/reports", response_model=FinalizeReportResponse, status_code=201)
async def finalize_report(
    body: FinalizeReportRequest,
    user_id: UUID = Depends(get_current_user_id),
    settings: Settings = Depends(get_app_settings),
    repo: ReportRepository = Depends(get_report_repository),
) -> JSONResponse:
    """Confirm category/description, finalize report, and run clustering/risk/alerts."""
    await repo.ensure_user_not_restricted(user_id=user_id, blocked_action="report_submit")

    payload, is_replay = await repo.finalize_report(
        report_id=body.report_id,
        user_id=user_id,
        idempotency_key=body.idempotency_key,
        category=body.category,
        user_description=body.user_description,
        latitude=body.latitude,
        longitude=body.longitude,
        location_source=body.location_source,
        location_accuracy_m=body.location_accuracy_m,
        observed_at=body.observed_at,
        request_human_review=body.request_human_review,
        settings=settings,
    )
    response_model = FinalizeReportResponse(**payload)
    return JSONResponse(
        status_code=200 if is_replay else 201,
        content=response_model.model_dump(mode="json"),
    )


@router.get("/reports/nearby", response_model=NearbyReportsResponse)
async def list_nearby_reports(
    min_lat: float = Query(..., ge=-90.0, le=90.0),
    min_lng: float = Query(..., ge=-180.0, le=180.0),
    max_lat: float = Query(..., ge=-90.0, le=90.0),
    max_lng: float = Query(..., ge=-180.0, le=180.0),
    limit: int = Query(default=50, ge=1, le=200),
    _: UUID = Depends(get_current_user_id),
    settings: Settings = Depends(get_app_settings),
    repo: ReportRepository = Depends(get_report_repository),
) -> NearbyReportsResponse:
    """Retrieve paginated public-safe reports within a bounded geographic box."""
    validate_bbox(min_lat, min_lng, max_lat, max_lng, settings.MAX_MAP_SPAN_DEGREES)
    rows = await repo.list_nearby_reports(
        min_lat=min_lat,
        min_lng=min_lng,
        max_lat=max_lat,
        max_lng=max_lng,
        limit=limit,
    )
    items = [
        NearbyReportItem(
            id=row["id"],
            category=row["category"],
            status=row["status"],
            public_location=PublicLocation(
                latitude=float(row["public_lat"]),
                longitude=float(row["public_lng"]),
            ),
            observed_at=row["observed_at"],
            created_at=row["created_at"],
        )
        for row in rows
    ]
    return NearbyReportsResponse(
        data=items,
        meta={
            "count": len(items),
            "generated_at": datetime.now(timezone.utc).isoformat(),
        },
    )


@router.get(
    "/reports/{report_id}",
    response_model=OwnerReportDetail | PublicReportDetail,
)
async def get_report_detail(
    report_id: UUID,
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
    storage: SupabaseStorageService = Depends(get_storage_service),
) -> OwnerReportDetail | PublicReportDetail:
    """Retrieve report detail using distinct owner vs public-safe DTOs."""
    detail = await repo.get_report_detail(report_id=report_id)
    if detail is None:
        raise AppError(
            code="RESOURCE_NOT_FOUND",
            message="Report not found.",
            status_code=404,
        )

    signed_url: str | None = None
    if detail.get("storage_path"):
        signed_url = await storage.create_signed_url(detail["storage_path"])

    if detail["user_id"] == user_id:
        return _build_owner_detail(detail, signed_url)

    return PublicReportDetail(
        id=detail["id"],
        category=detail["category"],
        user_description=detail.get("user_description"),
        status=detail["status"],
        public_location=PublicLocation(
            latitude=float(detail["public_lat"]),
            longitude=float(detail["public_lng"]),
        ),
        observed_at=detail["observed_at"],
        created_at=detail["created_at"],
        signed_image_url=signed_url,
        analysis=_parse_analysis(detail),
        reportability=detail.get("reportability"),
        hazard_certainty=detail.get("hazard_certainty"),
        ai_confidence=detail.get("ai_confidence"),
        environmental_severity=detail.get("environmental_severity"),
        requires_human_review=bool(detail.get("requires_human_review", False)),
        author_display_label=detail.get("author_display_label") or "Community member",
        cluster_id=detail.get("cluster_id"),
    )


@router.patch("/reports/{report_id}", response_model=OwnerReportDetail)
async def update_report_draft(
    report_id: UUID,
    body: UpdateReportRequest,
    user_id: UUID = Depends(get_current_user_id),
    settings: Settings = Depends(get_app_settings),
    repo: ReportRepository = Depends(get_report_repository),
    storage: SupabaseStorageService = Depends(get_storage_service),
) -> OwnerReportDetail:
    """Update owner-editable fields on a draft report before finalization."""
    updates = body.model_dump(exclude_unset=True)
    detail = await repo.update_draft_report(
        report_id=report_id,
        user_id=user_id,
        updates=updates,
        settings=settings,
    )
    signed_url: str | None = None
    if detail.get("storage_path"):
        signed_url = await storage.create_signed_url(detail["storage_path"])
    return _build_owner_detail(detail, signed_url)


@router.post("/reports/{report_id}/verify", response_model=ReportVerifyResponse)
async def verify_report(
    report_id: UUID,
    body: ReportVerifyRequest,
    user_id: UUID = Depends(get_current_user_id),
    settings: Settings = Depends(get_app_settings),
    repo: ReportRepository = Depends(get_report_repository),
) -> ReportVerifyResponse:
    """Record NGO/reviewer human verification for a finalized report."""
    result = await repo.verify_report(
        report_id=report_id,
        reviewer_user_id=user_id,
        decision=body.decision,
        inspection_notes=body.inspection_notes,
        ngo_id=body.ngo_id,
        settings=settings,
    )
    return ReportVerifyResponse(**result)
