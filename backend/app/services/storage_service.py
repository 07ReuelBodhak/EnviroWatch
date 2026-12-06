"""Private Supabase Storage client for sanitized report media and signed URLs."""

import logging
from urllib.parse import quote
from uuid import UUID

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
            self._settings.SUPABASE_SECRET_KEY.get_secret_value().strip()
            if self._settings.SUPABASE_SECRET_KEY is not None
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
        *,
        upsert: bool = False,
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
            "x-upsert": "true" if upsert else "false",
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

    async def delete_private_object(self, storage_path: str) -> None:
        """Delete a private object from Supabase Storage (idempotent on 404)."""
        base_url, service_key, bucket = self._require_config()
        clean_path = _sanitize_storage_path(storage_path)
        encoded_path = quote(clean_path, safe="/")
        url = f"{base_url}/storage/v1/object/{quote(bucket, safe='')}/{encoded_path}"
        headers = {
            "Authorization": f"Bearer {service_key}",
            "apikey": service_key,
        }

        try:
            async with httpx.AsyncClient(timeout=10.0, transport=self._transport) as client:
                response = await client.delete(url, headers=headers)
        except httpx.HTTPError as exc:
            logger.warning("Storage delete failed: %s", type(exc).__name__)
            raise AppError(
                code="AI_PROVIDER_UNAVAILABLE",
                message="Media storage deletion failed.",
                status_code=503,
            ) from exc

        if response.status_code not in (200, 204, 404):
            logger.warning("Storage delete returned HTTP %s", response.status_code)
            raise AppError(
                code="AI_PROVIDER_UNAVAILABLE",
                message="Media storage deletion failed.",
                status_code=503,
            )


class AuthAdminService:
    """Async Supabase Auth admin client for password re-verification and user deletion."""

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
            self._settings.SUPABASE_SECRET_KEY.get_secret_value().strip()
            if self._settings.SUPABASE_SECRET_KEY is not None
            else ""
        )
        publishable_key = (self._settings.SUPABASE_PUBLISHABLE_KEY or "").strip()
        if not base_url or not service_key:
            raise AppError(
                code="AI_PROVIDER_UNAVAILABLE",
                message="Auth administration service is not configured.",
                status_code=503,
            )
        return base_url, service_key, publishable_key

    async def verify_password_and_delete_auth_user(
        self,
        *,
        email: str | None,
        password: str,
        user_id: UUID,
    ) -> None:
        """Re-authenticate via password grant when publishable key is configured, then delete user."""
        base_url, service_key, publishable_key = self._require_config()
        admin_headers = {
            "Authorization": f"Bearer {service_key}",
            "apikey": service_key,
        }

        try:
            async with httpx.AsyncClient(timeout=10.0, transport=self._transport) as client:
                if publishable_key:
                    resolved_email = email
                    if not resolved_email:
                        user_resp = await client.get(
                            f"{base_url}/auth/v1/admin/users/{user_id}",
                            headers=admin_headers,
                        )
                        if user_resp.status_code == 200:
                            resolved_email = user_resp.json().get("email")

                    if not resolved_email:
                        raise AppError(
                            code="AUTH_REQUIRED",
                            message="Account email is required to verify password.",
                            status_code=401,
                        )

                    token_resp = await client.post(
                        f"{base_url}/auth/v1/token?grant_type=password",
                        headers={
                            "apikey": publishable_key,
                            "Content-Type": "application/json",
                        },
                        json={"email": resolved_email, "password": password},
                    )
                    if token_resp.status_code in (400, 401):
                        raise AppError(
                            code="AUTH_REQUIRED",
                            message="Invalid password for account deletion.",
                            status_code=401,
                        )
                    if token_resp.status_code != 200:
                        raise AppError(
                            code="AI_PROVIDER_UNAVAILABLE",
                            message="Password verification failed.",
                            status_code=503,
                        )

                delete_resp = await client.delete(
                    f"{base_url}/auth/v1/admin/users/{user_id}",
                    headers=admin_headers,
                )
        except AppError:
            raise
        except httpx.HTTPError as exc:
            logger.warning("Auth admin request failed: %s", type(exc).__name__)
            raise AppError(
                code="AI_PROVIDER_UNAVAILABLE",
                message="Auth administration service unavailable.",
                status_code=503,
            ) from exc

        if delete_resp.status_code not in (200, 204, 404):
            logger.warning("Auth user delete returned HTTP %s", delete_resp.status_code)
            raise AppError(
                code="AI_PROVIDER_UNAVAILABLE",
                message="Failed to delete authentication account.",
                status_code=503,
            )
