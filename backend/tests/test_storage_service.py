"""Unit tests for private Supabase Storage service."""

import httpx
import pytest

from app.core.config import Settings
from app.core.errors import AppError
from app.services.storage_service import SupabaseStorageService


@pytest.mark.anyio
async def test_storage_fails_closed_when_unconfigured() -> None:
    settings = Settings(SUPABASE_URL="https://example.supabase.co", SUPABASE_SERVICE_ROLE_KEY=None)
    service = SupabaseStorageService(settings)

    with pytest.raises(AppError) as exc_info:
        await service.upload_private_image("reports/u1/r1.jpg", b"abc", "image/jpeg")

    assert exc_info.value.status_code == 503
    assert exc_info.value.code == "AI_PROVIDER_UNAVAILABLE"


@pytest.mark.anyio
async def test_upload_and_signed_url_success_without_secret_leak() -> None:
    captured_requests: list[httpx.Request] = []

    def handler(request: httpx.Request) -> httpx.Response:
        captured_requests.append(request)
        if "/object/sign/" in request.url.path:
            return httpx.Response(
                200,
                json={"signedURL": "/object/sign/report-media/reports/u1/r1.jpg?token=abc"},
            )
        return httpx.Response(200, json={"Key": "report-media/reports/u1/r1.jpg"})

    settings = Settings(
        SUPABASE_URL="https://proj.supabase.co",
        SUPABASE_SERVICE_ROLE_KEY="super-secret-service-role-key",
        SUPABASE_STORAGE_BUCKET="report-media",
        SIGNED_URL_TTL_SECONDS=120,
    )
    service = SupabaseStorageService(settings, transport=httpx.MockTransport(handler))

    path = await service.upload_private_image("/reports/u1/r1.jpg", b"jpeg-bytes", "image/jpeg")
    assert path == "reports/u1/r1.jpg"
    assert captured_requests[0].headers["authorization"] == "Bearer super-secret-service-role-key"
    assert captured_requests[0].headers["content-type"] == "image/jpeg"

    signed_url = await service.create_signed_url(path)
    assert signed_url == "https://proj.supabase.co/storage/v1/object/sign/report-media/reports/u1/r1.jpg?token=abc"


@pytest.mark.anyio
async def test_storage_rejects_path_traversal_and_masks_http_errors() -> None:
    def handler(_: httpx.Request) -> httpx.Response:
        return httpx.Response(500, text="internal storage error with key")

    settings = Settings(
        SUPABASE_URL="https://proj.supabase.co",
        SUPABASE_SERVICE_ROLE_KEY="super-secret-service-role-key",
    )
    service = SupabaseStorageService(settings, transport=httpx.MockTransport(handler))

    with pytest.raises(AppError) as traversal_exc:
        await service.upload_private_image("../etc/passwd", b"abc", "image/jpeg")
    assert traversal_exc.value.status_code == 422

    with pytest.raises(AppError) as upload_exc:
        await service.upload_private_image("reports/u1/r1.jpg", b"abc", "image/jpeg")
    assert upload_exc.value.status_code == 503
    assert "super-secret-service-role-key" not in upload_exc.value.message
    assert "proj.supabase.co" not in upload_exc.value.message
