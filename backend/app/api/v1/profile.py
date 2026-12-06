"""User profile, dashboard, avatar, and account deletion endpoints under /api/v1."""

from uuid import UUID

from fastapi import APIRouter, Depends, File, UploadFile

from app.ai.image_sanitizer import (
    ImageTooLargeError,
    UnsupportedImageError,
    read_upload_bytes,
    sanitize_avatar_bytes,
)
from app.api import (
    get_app_settings,
    get_auth_admin_service,
    get_report_repository,
    get_storage_service,
)
from app.api.v1.schemas import (
    AccountDeleteRequest,
    AccountDeleteResponse,
    AvatarDeleteResponse,
    AvatarUploadResponse,
    ProfileDashboardResponse,
    ProfileResponse,
    ProfileUpsertRequest,
)
from app.core.auth import get_current_user_email, get_current_user_id
from app.core.config import Settings
from app.core.errors import AppError
from app.services.report_repository import ReportRepository
from app.services.storage_service import AuthAdminService, SupabaseStorageService

router = APIRouter(tags=["profile"])

_AVATAR_MIME_TO_EXT: dict[str, str] = {
    "image/jpeg": "jpg",
    "image/png": "png",
}


async def _resolve_avatar_url(
    storage: SupabaseStorageService,
    avatar_storage_path: str | None,
) -> str | None:
    if not avatar_storage_path:
        return None
    try:
        return await storage.create_signed_url(avatar_storage_path)
    except AppError:
        return None


def _build_profile_response(
    row: dict,
    avatar_url: str | None = None,
) -> ProfileResponse:
    return ProfileResponse(
        user_id=row["user_id"],
        username=row["username"],
        display_name=row.get("display_name"),
        avatar_url=avatar_url,
        is_deleted=bool(row.get("is_deleted", False)),
        created_at=row["created_at"],
    )


@router.get("/profile", response_model=ProfileResponse)
async def get_profile(
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
    storage: SupabaseStorageService = Depends(get_storage_service),
) -> ProfileResponse:
    """Return the authenticated user's public-safe profile."""
    row = await repo.get_profile(user_id)
    if row is None:
        raise AppError(
            code="RESOURCE_NOT_FOUND",
            message="Profile not found.",
            status_code=404,
        )
    avatar_url = await _resolve_avatar_url(storage, row.get("avatar_storage_path"))
    return _build_profile_response(row, avatar_url)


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
    return _build_profile_response(row)


@router.get("/profile/dashboard", response_model=ProfileDashboardResponse)
async def get_profile_dashboard(
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
    storage: SupabaseStorageService = Depends(get_storage_service),
) -> ProfileDashboardResponse:
    """Return the user's dashboard: stats, badges, my_reports, ngo_history, active_restriction."""
    dashboard = await repo.get_profile_dashboard(user_id=user_id)
    if dashboard is None:
        raise AppError(
            code="RESOURCE_NOT_FOUND",
            message="Profile not found.",
            status_code=404,
        )
    profile_row = dashboard["profile"]
    avatar_url = await _resolve_avatar_url(storage, profile_row.get("avatar_storage_path"))
    return ProfileDashboardResponse(
        profile=_build_profile_response(profile_row, avatar_url),
        stats=dashboard["stats"],
        badges=dashboard["badges"],
        my_reports=dashboard["my_reports"],
        ngo_history=dashboard["ngo_history"],
        active_restriction=dashboard.get("active_restriction"),
    )


@router.post("/profile/avatar", response_model=AvatarUploadResponse)
async def upload_profile_avatar(
    image: UploadFile = File(...),
    user_id: UUID = Depends(get_current_user_id),
    settings: Settings = Depends(get_app_settings),
    repo: ReportRepository = Depends(get_report_repository),
    storage: SupabaseStorageService = Depends(get_storage_service),
) -> AvatarUploadResponse:
    """Validate, square-crop, EXIF-strip, and store user avatar at avatars/{user_id}/avatar.{ext}."""
    try:
        raw_bytes = await read_upload_bytes(image, max_bytes=settings.MAX_IMAGE_SIZE_BYTES)
        sanitized = sanitize_avatar_bytes(raw_bytes, max_bytes=settings.MAX_IMAGE_SIZE_BYTES)
    except ImageTooLargeError as exc:
        raise AppError(code="IMAGE_TOO_LARGE", message=str(exc), status_code=413) from exc
    except UnsupportedImageError as exc:
        raise AppError(code="IMAGE_TYPE_UNSUPPORTED", message=str(exc), status_code=415) from exc

    ext = _AVATAR_MIME_TO_EXT.get(sanitized.mime_type, "jpg")
    storage_path = f"avatars/{user_id}/avatar.{ext}"
    await storage.upload_private_image(
        storage_path=storage_path,
        content=sanitized.sanitized_bytes,
        mime_type=sanitized.mime_type,
        upsert=True,
    )
    updated = await repo.update_profile_avatar(
        user_id=user_id,
        avatar_storage_path=storage_path,
    )
    previous_path = updated.get("previous_avatar_storage_path")
    if previous_path and previous_path != storage_path:
        await storage.delete_private_object(previous_path)

    avatar_url = await _resolve_avatar_url(storage, storage_path)
    return AvatarUploadResponse(avatar_storage_path=storage_path, avatar_url=avatar_url)


@router.delete("/profile/avatar", response_model=AvatarDeleteResponse)
async def delete_profile_avatar(
    user_id: UUID = Depends(get_current_user_id),
    repo: ReportRepository = Depends(get_report_repository),
    storage: SupabaseStorageService = Depends(get_storage_service),
) -> AvatarDeleteResponse:
    """Delete the authenticated user's profile avatar from storage and profile."""
    updated = await repo.update_profile_avatar(user_id=user_id, avatar_storage_path=None)
    previous_path = updated.get("previous_avatar_storage_path")
    if previous_path:
        await storage.delete_private_object(previous_path)
    return AvatarDeleteResponse(deleted=True)


@router.post("/profile/delete", response_model=AccountDeleteResponse)
async def delete_profile_account(
    body: AccountDeleteRequest,
    user_id: UUID = Depends(get_current_user_id),
    user_email: str | None = Depends(get_current_user_email),
    repo: ReportRepository = Depends(get_report_repository),
    storage: SupabaseStorageService = Depends(get_storage_service),
    auth_admin: AuthAdminService = Depends(get_auth_admin_service),
) -> AccountDeleteResponse:
    """Reauthenticate, cancel upcoming cleanups, anonymize profile, and delete auth user."""
    existing_audit = await repo.get_deletion_audit(user_id=user_id)
    if existing_audit is not None:
        return AccountDeleteResponse(**existing_audit, idempotent=True)

    await auth_admin.verify_password_and_delete_auth_user(
        email=user_email,
        password=body.password,
        user_id=user_id,
    )

    avatar_deleted = False
    profile_row = await repo.get_profile(user_id)
    if profile_row and profile_row.get("avatar_storage_path"):
        await storage.delete_private_object(profile_row["avatar_storage_path"])
        avatar_deleted = True

    audit = await repo.finalize_account_deletion(
        user_id=user_id,
        avatar_deleted=avatar_deleted,
    )
    return AccountDeleteResponse(**audit, idempotent=False)
