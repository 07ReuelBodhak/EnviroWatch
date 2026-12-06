"""Private Supabase Storage client for sanitized report media and signed URLs."""

import logging
from urllib.parse import quote

import httpx

from app.core.config import Settings
from app.core.errors import AppError

logger = logging.getLogger(__name__)


def _sanitize_storage_path(storage_path: str) -> str:
    """Validate and normalize an object key inside the private storage bucket."""
    cleaned = storage_path.strip().lstrip("/")
    if not cleaned or ".." in cleaned.split("/"):
        raise AppError(
            code="VALIDATION_ERROR",
            message="Invalid media storage path.",
            status_code=422,
        )
    return cleaned


class SupabaseStorageService:
    """Async client for private Supabase Storage uploads and short-lived signed URLs."""

    def __init__(
        self,
        settings: Settings,
        *,
        transport: httpx.AsyncBaseTransport | None = None,
    ) -> None:
        self._settings = settings
        self._transport = transport

    def _require_config(self) -> tuple[str, str, str]:
        base_url = (self._settings.SUPABASE_URL or "").strip().rstrip("/")
        service_key = (
            self._settings.SUPABASE_SERVICE_ROLE_KEY.get_secret_value().strip()
            if self._settings.SUPABASE_SERVICE_ROLE_KEY is not None
            else ""
        )
        bucket = (self._settings.SUPABASE_STORAGE_BUCKET or "").strip()
        if not base_url or not service_key or not bucket:
            raise AppError(
                code="AI_PROVIDER_UNAVAILABLE",
                message="Private media storage is not configured.",
                status_code=503,
            )
        return base_url, service_key, bucket

    async def upload_private_image(
        self,
        storage_path: str,
        content: bytes,
        mime_type: str,
    ) -> str:
        """Upload sanitized image bytes to the private bucket and return the object path."""
        base_url, service_key, bucket = self._require_config()
        clean_path = _sanitize_storage_path(storage_path)
        encoded_path = quote(clean_path, safe="/")
        url = f"{base_url}/storage/v1/object/{quote(bucket, safe='')}/{encoded_path}"
        headers = {
            "Authorization": f"Bearer {service_key}",
            "apikey": service_key,
            "Content-Type": mime_type,
            "x-upsert": "false",
        }

        try:
            async with httpx.AsyncClient(timeout=10.0, transport=self._transport) as client:
                response = await client.post(url, content=content, headers=headers)
        except httpx.HTTPError as exc:
            logger.warning("Storage upload failed: %s", type(exc).__name__)
            raise AppError(
                code="AI_PROVIDER_UNAVAILABLE",
                message="Media storage upload failed.",
                status_code=503,
            ) from exc

        if response.status_code not in (200, 201):
            logger.warning("Storage upload returned HTTP %s", response.status_code)
            raise AppError(
                code="AI_PROVIDER_UNAVAILABLE",
                message="Media storage upload failed.",
                status_code=503,
            )

        return clean_path

    async def create_signed_url(
        self,
        storage_path: str,
        expires_in: int | None = None,
    ) -> str:
        """Generate a short-lived signed URL for an authorized viewer."""
        base_url, service_key, bucket = self._require_config()
        clean_path = _sanitize_storage_path(storage_path)
        ttl = expires_in if expires_in is not None else self._settings.SIGNED_URL_TTL_SECONDS
        if ttl <= 0:
            raise ValueError("expires_in must be positive")

        encoded_path = quote(clean_path, safe="/")
        url = f"{base_url}/storage/v1/object/sign/{quote(bucket, safe='')}/{encoded_path}"
        headers = {
            "Authorization": f"Bearer {service_key}",
            "apikey": service_key,
            "Content-Type": "application/json",
        }

        try:
            async with httpx.AsyncClient(timeout=10.0, transport=self._transport) as client:
                response = await client.post(url, json={"expiresIn": ttl}, headers=headers)
        except httpx.HTTPError as exc:
            logger.warning("Signed URL generation failed: %s", type(exc).__name__)
            raise AppError(
                code="AI_PROVIDER_UNAVAILABLE",
                message="Failed to generate signed media URL.",
                status_code=503,
            ) from exc

        if response.status_code != 200:
            logger.warning("Signed URL generation returned HTTP %s", response.status_code)
            raise AppError(
                code="AI_PROVIDER_UNAVAILABLE",
                message="Failed to generate signed media URL.",
                status_code=503,
            )

        try:
            payload = response.json()
        except ValueError as exc:
            raise AppError(
                code="AI_PROVIDER_UNAVAILABLE",
                message="Failed to parse signed media URL response.",
                status_code=503,
            ) from exc

        signed_raw = payload.get("signedURL") or payload.get("signedUrl")
        if not isinstance(signed_raw, str) or not signed_raw.strip():
            raise AppError(
                code="AI_PROVIDER_UNAVAILABLE",
                message="Signed media URL missing from storage response.",
                status_code=503,
            )

        signed = signed_raw.strip()
        if signed.startswith(("http://", "https://")):
            return signed
        if signed.startswith("/storage/v1/"):
            return f"{base_url}{signed}"
        if signed.startswith("/"):
            return f"{base_url}/storage/v1{signed}"
        return f"{base_url}/storage/v1/{signed}"
