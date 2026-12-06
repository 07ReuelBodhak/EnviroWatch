"""NGO cleanup project, funding approval, participation, attendance, and completion endpoints."""

from uuid import UUID

from fastapi import APIRouter, Depends, Query

from app.api import get_app_settings, get_report_repository
from app.api.v1.schemas import (
    CleanupApplicationDecisionRequest,
    CleanupApplicationResponse,
    CleanupApplyRequest,
    CleanupAttendanceRequest,
    CleanupAttendanceResponse,
    CleanupCompleteRequest,
    CleanupCompleteResponse,
    CleanupListResponse,
    CleanupProjectCreateRequest,
    CleanupProjectResponse,
    NoShowAllegationCreateRequest,
    NoShowAllegationResponse,
)
from app.core.auth import get_current_user_id
from app.core.config import Settings
from app.core.errors import AppError
from app.services.report_repository import ReportRepository

router = APIRouter(tags=["cleanups"])


@router.get("/cleanups", response_model=CleanupListResponse)
async def list_cleanups(
    limit: int = Query(default=50, ge=1, le=200),
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> CleanupListResponse:
    """List public-safe NGO cleanup opportunities and remediation statuses."""
    items = await repo.list_cleanup_projects(user_id=user_id, limit=limit)
    return CleanupListResponse(data=[CleanupProjectResponse(**item) for item in items])


@router.get("/cleanups/{project_id}", response_model=CleanupProjectResponse)
async def get_cleanup_detail(
    project_id: UUID,
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> CleanupProjectResponse:
    """Retrieve a single public-safe cleanup project detail."""
    item = await repo.get_cleanup_project(project_id=project_id, user_id=user_id)
    if item is None:
        raise AppError(
            code="RESOURCE_NOT_FOUND",
            message="Cleanup project not found.",
            status_code=404,
        )
    return CleanupProjectResponse(**item)


@router.post("/cleanups", response_model=CleanupProjectResponse, status_code=201)
async def create_cleanup(
    body: CleanupProjectCreateRequest,
    user_id: UUID = Depends(get_current_user_id),
    settings: Settings = Depends(get_app_settings),
    repo: ReportRepository = Depends(get_report_repository),
) -> CleanupProjectResponse:
    """Propose an NGO cleanup project for an eligible incident cluster."""
    created = await repo.create_cleanup_project(
        user_id=user_id,
        cluster_id=body.cluster_id,
        ngo_id=body.ngo_id,
        title=body.title,
        scheduled_start=body.scheduled_start,
        scheduled_end=body.scheduled_end,
        safety_requirements=body.safety_requirements,
        participant_roles=body.participant_roles,
        budget_inr=body.budget_inr,
        settings=settings,
    )
    return CleanupProjectResponse(**created)


@router.post("/cleanups/{project_id}/approve-funding", response_model=CleanupProjectResponse)
async def approve_cleanup_funding(
    project_id: UUID,
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> CleanupProjectResponse:
    """Independently approve funding for a proposed cleanup project."""
    updated = await repo.approve_cleanup_funding(
        project_id=project_id,
        approver_user_id=user_id,
    )
    return CleanupProjectResponse(**updated)


@router.post("/cleanups/{project_id}/apply", response_model=CleanupApplicationResponse, status_code=201)
async def apply_for_cleanup(
    project_id: UUID,
    body: CleanupApplyRequest,
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> CleanupApplicationResponse:
    """Apply for a paid or volunteer_unpaid cleanup role."""
    await repo.ensure_user_not_restricted(user_id=user_id, blocked_action="cleanup_apply")

    application = await repo.apply_for_cleanup(
        project_id=project_id,
        user_id=user_id,
        role_name=body.role_name,
        participation_type=body.participation_type,
    )
    return CleanupApplicationResponse(**application)


@router.patch(
    "/cleanups/{project_id}/applications/{app_id}",
    response_model=CleanupApplicationResponse,
)
async def decide_cleanup_application(
    project_id: UUID,
    app_id: UUID,
    body: CleanupApplicationDecisionRequest,
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> CleanupApplicationResponse:
    """Select or reject a cleanup participant application."""
    updated = await repo.decide_cleanup_application(
        project_id=project_id,
        app_id=app_id,
        actor_user_id=user_id,
        status=body.status,
    )
    return CleanupApplicationResponse(**updated)


@router.post(
    "/cleanups/{project_id}/attendance",
    response_model=CleanupAttendanceResponse,
    status_code=201,
)
async def record_cleanup_attendance(
    project_id: UUID,
    body: CleanupAttendanceRequest,
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> CleanupAttendanceResponse:
    """Record supervisor-verified attendance, training, certificate, and compensation."""
    record = await repo.record_cleanup_attendance(
        project_id=project_id,
        actor_user_id=user_id,
        application_id=body.application_id,
        verified_hours=body.verified_hours,
        training_completed=body.training_completed,
        training_code=body.training_code,
        certificate_issued=body.certificate_issued,
        compensation_status=body.compensation_status,
        payout_amount_inr=body.payout_amount_inr,
        payout_reference=body.payout_reference,
    )
    return CleanupAttendanceResponse(**record)


@router.post("/cleanups/{project_id}/complete", response_model=CleanupCompleteResponse)
async def complete_cleanup_project(
    project_id: UUID,
    body: CleanupCompleteRequest,
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> CleanupCompleteResponse:
    """Complete cleanup and transition cluster to reassessment_needed without downgrading risk."""
    result = await repo.complete_cleanup_project(
        project_id=project_id,
        actor_user_id=user_id,
        completion_notes=body.completion_notes,
        waste_handover_summary=body.waste_handover_summary,
        after_media_storage_path=body.after_media_storage_path,
    )
    return CleanupCompleteResponse(**result)


@router.post("/cleanups/{project_id}/cancel", response_model=CleanupApplicationResponse)
async def cancel_cleanup_application(
    project_id: UUID,
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> CleanupApplicationResponse:
    """Cancel user's cleanup application before the cancellation deadline without penalty."""
    cancelled = await repo.cancel_cleanup_application(
        project_id=project_id,
        user_id=user_id,
    )
    return CleanupApplicationResponse(**cancelled)


@router.post(
    "/cleanups/{project_id}/no-show",
    response_model=NoShowAllegationResponse,
    status_code=201,
)
async def submit_no_show_allegation(
    project_id: UUID,
    body: NoShowAllegationCreateRequest,
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> NoShowAllegationResponse:
    """NGO supervisor submits a no-show allegation (never auto-restricts)."""
    allegation = await repo.submit_no_show_allegation(
        project_id=project_id,
        actor_user_id=user_id,
        application_id=body.application_id,
        reason=body.reason.strip(),
        evidence_summary=body.evidence_summary.strip(),
    )
    return NoShowAllegationResponse(**allegation)
