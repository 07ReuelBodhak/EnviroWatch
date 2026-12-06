"""Independent moderation and restriction appeal endpoints under /api/v1."""

from uuid import UUID

from fastapi import APIRouter, Depends

from app.api import get_app_settings, get_report_repository
from app.api.v1.schemas import (
    AccountRestrictionSummary,
    AppealDecisionRequest,
    AppealDecisionResponse,
    NoShowDecisionRequest,
    NoShowDecisionResponse,
    RestrictionAppealCreateRequest,
    RestrictionAppealResponse,
)
from app.core.auth import get_current_user_id
from app.core.config import Settings
from app.services.report_repository import ReportRepository

router = APIRouter(tags=["moderation"])


@router.post(
    "/moderation/no-shows/{allegation_id}/decide",
    response_model=NoShowDecisionResponse,
)
async def decide_no_show_allegation(
    allegation_id: UUID,
    body: NoShowDecisionRequest,
    user_id: UUID = Depends(get_current_user_id),
    settings: Settings = Depends(get_app_settings),
    repo: ReportRepository = Depends(get_report_repository),
) -> NoShowDecisionResponse:
    """Independent reviewer/admin confirms or rejects a no-show allegation."""
    result = await repo.decide_no_show_allegation(
        allegation_id=allegation_id,
        reviewer_user_id=user_id,
        decision=body.decision,
        settings=settings,
    )
    restriction = result.get("restriction")
    return NoShowDecisionResponse(
        allegation_id=result["allegation_id"],
        status=result["status"],
        reviewed_by=result["reviewed_by"],
        reviewed_at=result["reviewed_at"],
        restriction=(
            AccountRestrictionSummary(**restriction) if restriction is not None else None
        ),
    )


@router.post(
    "/restrictions/{restriction_id}/appeal",
    response_model=RestrictionAppealResponse,
    status_code=201,
)
async def submit_restriction_appeal(
    restriction_id: UUID,
    body: RestrictionAppealCreateRequest,
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> RestrictionAppealResponse:
    """Allow a restricted account owner to submit an appeal."""
    appeal = await repo.submit_restriction_appeal(
        restriction_id=restriction_id,
        user_id=user_id,
        appeal_reason=body.appeal_reason.strip(),
    )
    return RestrictionAppealResponse(**appeal)


@router.post(
    "/moderation/appeals/{appeal_id}/decide",
    response_model=AppealDecisionResponse,
)
async def decide_restriction_appeal(
    appeal_id: UUID,
    body: AppealDecisionRequest,
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> AppealDecisionResponse:
    """Independent reviewer/admin approves (overturns restriction) or rejects an appeal."""
    result = await repo.decide_restriction_appeal(
        appeal_id=appeal_id,
        reviewer_user_id=user_id,
        decision=body.decision,
        reviewer_notes=body.reviewer_notes.strip() if body.reviewer_notes else None,
    )
    return AppealDecisionResponse(**result)
