"""User profile endpoints under /api/v1."""

from uuid import UUID

from fastapi import APIRouter, Depends

from app.api import get_report_repository
from app.api.v1.schemas import ProfileResponse, ProfileUpsertRequest
from app.core.auth import get_current_user_id
from app.core.errors import AppError
from app.services.report_repository import ReportRepository

router = APIRouter(tags=["profile"])


@router.get("/profile", response_model=ProfileResponse)
async def get_profile(
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> ProfileResponse:
    """Return the authenticated user's public-safe profile."""
    row = await repo.get_profile(user_id)
    if row is None:
        raise AppError(
            code="RESOURCE_NOT_FOUND",
            message="Profile not found.",
            status_code=404,
        )
    return ProfileResponse(**row)


@router.put("/profile", response_model=ProfileResponse)
async def upsert_profile(
    body: ProfileUpsertRequest,
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
) -> ProfileResponse:
    """Create or update the authenticated user's public-safe profile."""
    row = await repo.upsert_profile(
        user_id=user_id,
        username=body.username.strip(),
        display_name=body.display_name.strip() if body.display_name else None,
    )
    return ProfileResponse(**row)
