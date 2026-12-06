"""PostgreSQL + PostGIS repository for EnviroWatch reports, clusters, risk, and alerts."""

from datetime import datetime, timezone
import hashlib
import json
from typing import Any
from uuid import UUID

import asyncpg

from app.ai.image_fingerprint import ImageFingerprint, StoredFingerprint
from app.ai.schemas import AIAnalysisResult
from app.core.config import Settings
from app.core.errors import AppError
from app.services.alert_service import (
    NotificationPreference,
    RecentAlert,
    evaluate_alert_candidates,
)
from app.services.badge_service import evaluate_user_badges
from app.services.clustering_service import ClusterResult, ReportPoint, cluster_reports
from app.services.geo_privacy import generalize_coordinates
from app.services.restriction_service import (
    compute_progressive_restriction,
    is_restriction_active,
    raise_if_restricted,
)
from app.services.risk_service import RULE_VERSION, assess_cluster_risk

PROFILE_REQUIRED_MESSAGE = "Profile setup required before submitting reports or alert preferences"

CLUSTER_ELIGIBLE_REPORT_STATUSES = ("submitted", "verified", "cleanup_in_progress")
MAP_VISIBLE_CLUSTER_STATUSES = (
    "active",
    "ngo_approved",
    "cleanup_in_progress",
    "completed_pending_reassessment",
    "reassessment_needed",
)
FINALIZED_REPORT_STATUSES = (
    "submitted",
    "not_reportable",
    "pending_human_review",
    "verified",
    "cleanup_in_progress",
    "resolved",
)


def _resolve_finalized_status(
    *,
    reportability: str | None,
    requires_human_review: bool,
    request_human_review: bool,
) -> tuple[str, bool]:
    """Determine (next_status, should_cluster) from persisted V2 screening fields."""
    if reportability == "not_reportable":
        if request_human_review:
            return "pending_human_review", False
        return "not_reportable", False
    if reportability == "uncertain" or requires_human_review:
        return "pending_human_review", False
    return "submitted", True


def _advisory_lock_key(public_lat: float, public_lng: float) -> int:
    """Compute a deterministic signed 64-bit advisory lock key for a generalized cell."""
    digest = hashlib.sha256(f"{public_lat:.6f}:{public_lng:.6f}".encode("utf-8")).digest()
    return int.from_bytes(digest[:8], "big", signed=True)


def _decode_json(value: Any, default: Any) -> Any:
    """Decode asyncpg jsonb text or pass through already-decoded values."""
    if value is None:
        return default
    if isinstance(value, str):
        return json.loads(value)
    return value


def _derive_initial_category(analysis: AIAnalysisResult | None) -> str:
    """Pick the first observed category for a draft report, defaulting to other_uncertain."""
    if analysis and analysis.observations:
        return analysis.observations[0].category
    return "other_uncertain"


def _require_pool(pool: asyncpg.Pool | None) -> asyncpg.Pool:
    if pool is None:
        raise AppError(
            code="INTERNAL_ERROR",
            message="Database is not configured.",
            status_code=503,
        )
    return pool


class ReportRepository:
    """Short-lived connection repository for EnviroWatch domain persistence."""

    def __init__(self, pool: asyncpg.Pool | None) -> None:
        self._pool = _require_pool(pool)

    async def get_profile(self, user_id: UUID) -> dict[str, Any] | None:
        """Fetch a user's public-safe profile by user_id, or None if not created yet."""
        query = """
            SELECT user_id, username, display_name, avatar_storage_path, is_deleted, created_at
            FROM public.profiles
            WHERE user_id = $1
        """
        async with self._pool.acquire(timeout=5) as conn:
            row = await conn.fetchrow(query, user_id)
        return dict(row) if row is not None else None

    async def upsert_profile(
        self,
        *,
        user_id: UUID,
        username: str,
        display_name: str | None,
    ) -> dict[str, Any]:
        """Create or update a user's public-safe profile."""
        query = """
            INSERT INTO public.profiles (user_id, username, display_name)
            VALUES ($1, $2, $3)
            ON CONFLICT (user_id) DO UPDATE
            SET username = EXCLUDED.username,
                display_name = EXCLUDED.display_name
            RETURNING user_id, username, display_name, created_at
        """
        try:
            async with self._pool.acquire(timeout=5) as conn:
                row = await conn.fetchrow(query, user_id, username, display_name)
        except asyncpg.UniqueViolationError as exc:
            raise AppError(
                code="REPORT_CONFLICT",
                message="Username is already taken.",
                status_code=409,
            ) from exc
        return dict(row)

    async def count_recent_user_analyses(self, *, user_id: UUID, window_hours: int = 1) -> int:
        """Count recent report analysis attempts by a user within the rate-limit window."""
        query = """
            SELECT COUNT(*)::int
            FROM public.reports
            WHERE user_id = $1
              AND created_at >= now() - ($2 * interval '1 hour')
        """
        async with self._pool.acquire(timeout=5) as conn:
            count = await conn.fetchval(query, user_id, window_hours)
        return int(count or 0)

    async def acquire_fingerprint_reservation(
        self,
        *,
        fingerprint_key: str,
        user_id: UUID,
        ttl_seconds: int,
    ) -> bool:
        """Acquire a short-lived reservation row so concurrent duplicates do not both call AI."""
        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                await conn.execute(
                    "DELETE FROM public.image_fingerprint_reservations WHERE expires_at <= now()"
                )
                try:
                    inserted = await conn.fetchval(
                        """
                        INSERT INTO public.image_fingerprint_reservations (
                            fingerprint_key, user_id, expires_at
                        )
                        VALUES ($1, $2, now() + ($3 * interval '1 second'))
                        ON CONFLICT (fingerprint_key) DO NOTHING
                        RETURNING fingerprint_key
                        """,
                        fingerprint_key,
                        user_id,
                        ttl_seconds,
                    )
                except asyncpg.ForeignKeyViolationError as exc:
                    raise AppError(
                        code="VALIDATION_ERROR",
                        message=PROFILE_REQUIRED_MESSAGE,
                        status_code=422,
                    ) from exc
        return inserted is not None

    async def release_fingerprint_reservation(
        self,
        *,
        fingerprint_key: str,
        user_id: UUID,
    ) -> None:
        """Release a short-lived fingerprint reservation row."""
        async with self._pool.acquire(timeout=5) as conn:
            await conn.execute(
                """
                DELETE FROM public.image_fingerprint_reservations
                WHERE fingerprint_key = $1 AND user_id = $2
                """,
                fingerprint_key,
                user_id,
            )

    async def fetch_recent_fingerprints(self, *, window_days: int) -> list[StoredFingerprint]:
        """Fetch global stored image fingerprints within DUPLICATE_WINDOW_DAYS."""
        query = """
            SELECT
                f.report_id,
                f.user_id,
                f.original_sha256,
                f.canonical_pixel_sha256,
                f.phash,
                f.crop_resistant_hash,
                extensions.ST_Y(f.location_exact::extensions.geometry) AS latitude_exact,
                extensions.ST_X(f.location_exact::extensions.geometry) AS longitude_exact,
                extensions.ST_Y(r.location_public::extensions.geometry) AS public_latitude,
                extensions.ST_X(r.location_public::extensions.geometry) AS public_longitude
            FROM public.image_fingerprints f
            JOIN public.reports r ON r.id = f.report_id
            WHERE f.created_at >= now() - ($1 * interval '1 day')
              AND r.status <> 'rejected_by_validation'
        """
        async with self._pool.acquire(timeout=5) as conn:
            rows = await conn.fetch(query, window_days)

        return [
            StoredFingerprint(
                report_id=str(row["report_id"]),
                user_id=str(row["user_id"]),
                original_sha256=row["original_sha256"],
                canonical_pixel_sha256=row["canonical_pixel_sha256"],
                phash=row["phash"],
                crop_resistant_hash=row["crop_resistant_hash"],
                latitude_exact=float(row["latitude_exact"]),
                longitude_exact=float(row["longitude_exact"]),
                public_latitude=float(row["public_latitude"]),
                public_longitude=float(row["public_longitude"]),
            )
            for row in rows
        ]

    async def create_analyzed_draft(
        self,
        *,
        report_id: UUID,
        user_id: UUID,
        idempotency_key: str,
        latitude: float,
        longitude: float,
        location_source: str,
        location_accuracy_m: float | None,
        observed_at: datetime,
        storage_path: str,
        mime_type: str,
        file_size_bytes: int,
        fingerprint: ImageFingerprint,
        status: str,
        model_id: str,
        prompt_version: str,
        classification_status: str,
        analysis_payload: dict[str, Any],
        reportability: str | None = None,
        hazard_certainty: str | None = None,
        ai_confidence: str | None = None,
        environmental_severity: str | None = None,
        requires_human_review: bool = False,
        settings: Settings,
    ) -> dict[str, Any]:
        """Persist a newly analyzed draft report, media metadata, AI analysis, and fingerprint."""
        public_lat, public_lng = generalize_coordinates(
            latitude, longitude, settings.PUBLIC_LOCATION_GRID_METRES
        )
        initial_category = (
            analysis_payload["observations"][0]["category"]
            if analysis_payload.get("observations")
            else "other_uncertain"
        )
        try:
            async with self._pool.acquire(timeout=5) as conn:
                async with conn.transaction():
                    existing = await conn.fetchrow(
                        """
                        SELECT id, status
                        FROM public.reports
                        WHERE user_id = $1 AND idempotency_key = $2
                        FOR UPDATE
                        """,
                        user_id,
                        idempotency_key,
                    )
                    if existing is not None:
                        if existing["status"] in FINALIZED_REPORT_STATUSES:
                            raise AppError(
                                code="REPORT_CONFLICT",
                                message="Idempotency key already used for a submitted report.",
                                status_code=409,
                            )
                        return {"report_id": existing["id"], "status": existing["status"]}

                    await conn.execute(
                        """
                        INSERT INTO public.reports (
                            id, user_id, idempotency_key, category, status,
                            location_exact, location_public, location_source,
                            location_accuracy_m, observed_at,
                            reportability, hazard_certainty, ai_confidence,
                            environmental_severity, requires_human_review
                        )
                        VALUES (
                            $1, $2, $3, $4, $5,
                            extensions.ST_SetSRID(extensions.ST_MakePoint($6, $7), 4326)::extensions.geography,
                            extensions.ST_SetSRID(extensions.ST_MakePoint($8, $9), 4326)::extensions.geography,
                            $10, $11, $12,
                            $13, $14, $15, $16, $17
                        )
                        """,
                        report_id,
                        user_id,
                        idempotency_key,
                        initial_category,
                        status,
                        longitude,
                        latitude,
                        public_lng,
                        public_lat,
                        location_source,
                        location_accuracy_m,
                        observed_at,
                        reportability,
                        hazard_certainty,
                        ai_confidence,
                        environmental_severity,
                        requires_human_review,
                    )
                    await conn.execute(
                        """
                        INSERT INTO public.report_media (
                            report_id, storage_path, mime_type, file_size_bytes,
                            content_hash, exif_stripped
                        )
                        VALUES ($1, $2, $3, $4, $5, true)
                        """,
                        report_id,
                        storage_path,
                        mime_type,
                        file_size_bytes,
                        fingerprint.original_sha256,
                    )
                    schema_version = str(analysis_payload.get("schema_version", "2"))
                    await conn.execute(
                        """
                        INSERT INTO public.ai_analyses (
                            report_id, model_id, prompt_version, schema_version,
                            classification_status, result_json
                        )
                        VALUES ($1, $2, $3, $4, $5, $6::jsonb)
                        """,
                        report_id,
                        model_id,
                        prompt_version,
                        schema_version,
                        classification_status,
                        json.dumps(analysis_payload),
                    )
                    await conn.execute(
                        """
                        INSERT INTO public.image_fingerprints (
                            report_id, user_id, original_sha256, canonical_pixel_sha256,
                            phash, crop_resistant_hash, location_exact
                        )
                        VALUES (
                            $1, $2, $3, $4, $5, $6,
                            extensions.ST_SetSRID(extensions.ST_MakePoint($7, $8), 4326)::extensions.geography
                        )
                        """,
                        report_id,
                        user_id,
                        fingerprint.original_sha256,
                        fingerprint.canonical_pixel_sha256,
                        fingerprint.phash,
                        fingerprint.crop_resistant_hash,
                        longitude,
                        latitude,
                    )
                    await conn.execute(
                        """
                        INSERT INTO public.report_status_events (
                            report_id, from_status, to_status, actor_id
                        )
                        VALUES ($1, NULL, $2, $3)
                        """,
                        report_id,
                        status,
                        user_id,
                    )
        except asyncpg.ForeignKeyViolationError as exc:
            raise AppError(
                code="VALIDATION_ERROR",
                message=PROFILE_REQUIRED_MESSAGE,
                status_code=422,
            ) from exc

        return {"report_id": report_id, "status": status}

    async def get_report_detail(self, *, report_id: UUID) -> dict[str, Any] | None:
        """Fetch report detail, latest media path, and latest AI analysis."""
        query = """
            SELECT
                r.id,
                r.user_id,
                r.idempotency_key,
                r.category,
                r.user_description,
                r.status,
                r.location_source,
                r.location_accuracy_m,
                r.observed_at,
                r.created_at,
                r.updated_at,
                r.reportability,
                r.hazard_certainty,
                r.ai_confidence,
                r.environmental_severity,
                r.requires_human_review,
                extensions.ST_Y(r.location_exact::extensions.geometry) AS exact_lat,
                extensions.ST_X(r.location_exact::extensions.geometry) AS exact_lng,
                extensions.ST_Y(r.location_public::extensions.geometry) AS public_lat,
                extensions.ST_X(r.location_public::extensions.geometry) AS public_lng,
                m.storage_path,
                a.classification_status,
                a.result_json,
                cr.cluster_id,
                CASE
                    WHEN p.user_id IS NULL OR COALESCE(p.is_deleted, false) THEN 'Community member'
                    WHEN NULLIF(BTRIM(p.display_name), '') IS NOT NULL THEN BTRIM(p.display_name)
                    WHEN NULLIF(BTRIM(p.username), '') IS NOT NULL THEN '@' || BTRIM(p.username)
                    ELSE 'Community member'
                END AS author_display_label
            FROM public.reports r
            LEFT JOIN public.profiles p ON p.user_id = r.user_id
            LEFT JOIN LATERAL (
                SELECT cluster_id
                FROM public.cluster_reports
                WHERE report_id = r.id
                ORDER BY added_at DESC
                LIMIT 1
            ) cr ON true
            LEFT JOIN LATERAL (
                SELECT storage_path
                FROM public.report_media
                WHERE report_id = r.id
                ORDER BY created_at DESC
                LIMIT 1
            ) m ON true
            LEFT JOIN LATERAL (
                SELECT classification_status, result_json
                FROM public.ai_analyses
                WHERE report_id = r.id
                ORDER BY created_at DESC
                LIMIT 1
            ) a ON true
            WHERE r.id = $1
        """
        async with self._pool.acquire(timeout=5) as conn:
            row = await conn.fetchrow(query, report_id)
        if row is None:
            return None
        data = dict(row)
        data["result_json"] = _decode_json(data.get("result_json"), None)
        return data

    async def update_draft_report(
        self,
        *,
        report_id: UUID,
        user_id: UUID,
        updates: dict[str, Any],
        settings: Settings,
    ) -> dict[str, Any]:
        """Update allowed owner-editable fields before report finalization."""
        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                row = await conn.fetchrow(
                    """
                    SELECT
                        id, user_id, status, category, user_description,
                        location_source, location_accuracy_m, observed_at,
                        extensions.ST_Y(location_exact::extensions.geometry) AS exact_lat,
                        extensions.ST_X(location_exact::extensions.geometry) AS exact_lng
                    FROM public.reports
                    WHERE id = $1
                    FOR UPDATE
                    """,
                    report_id,
                )
                if row is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Report not found.",
                        status_code=404,
                    )
                if row["user_id"] != user_id:
                    raise AppError(
                        code="FORBIDDEN",
                        message="Only the report owner can modify this draft.",
                        status_code=403,
                    )
                if row["status"] not in ("awaiting_user_review", "processing_failed"):
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="Report can no longer be edited in its current status.",
                        status_code=409,
                    )

                new_lat = updates["latitude"] if updates.get("latitude") is not None else float(row["exact_lat"])
                new_lng = updates["longitude"] if updates.get("longitude") is not None else float(row["exact_lng"])
                public_lat, public_lng = generalize_coordinates(
                    new_lat, new_lng, settings.PUBLIC_LOCATION_GRID_METRES
                )
                new_category = updates["category"] if updates.get("category") is not None else row["category"]
                new_desc = (
                    updates["user_description"]
                    if "user_description" in updates
                    else row["user_description"]
                )
                new_source = (
                    updates["location_source"]
                    if updates.get("location_source") is not None
                    else row["location_source"]
                )
                new_acc = (
                    updates["location_accuracy_m"]
                    if "location_accuracy_m" in updates
                    else row["location_accuracy_m"]
                )
                new_obs = updates["observed_at"] if updates.get("observed_at") is not None else row["observed_at"]

                await conn.execute(
                    """
                    UPDATE public.reports
                    SET category = $2,
                        user_description = $3,
                        location_exact = extensions.ST_SetSRID(extensions.ST_MakePoint($4, $5), 4326)::extensions.geography,
                        location_public = extensions.ST_SetSRID(extensions.ST_MakePoint($6, $7), 4326)::extensions.geography,
                        location_source = $8,
                        location_accuracy_m = $9,
                        observed_at = $10
                    WHERE id = $1
                    """,
                    report_id,
                    new_category,
                    new_desc,
                    new_lng,
                    new_lat,
                    public_lng,
                    public_lat,
                    new_source,
                    new_acc,
                    new_obs,
                )

        detail = await self.get_report_detail(report_id=report_id)
        if detail is None:
            raise AppError(code="RESOURCE_NOT_FOUND", message="Report not found.", status_code=404)
        return detail

    async def finalize_report(
        self,
        *,
        report_id: UUID,
        user_id: UUID,
        idempotency_key: str,
        category: str,
        user_description: str | None,
        latitude: float,
        longitude: float,
        location_source: str,
        location_accuracy_m: float | None,
        observed_at: datetime,
        request_human_review: bool = False,
        settings: Settings,
    ) -> tuple[dict[str, Any], bool]:
        """Finalize a report, run clustering/risk/alerts atomically, and support idempotent replay."""
        public_lat, public_lng = generalize_coordinates(
            latitude, longitude, settings.PUBLIC_LOCATION_GRID_METRES
        )
        lock_key = _advisory_lock_key(public_lat, public_lng)

        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                idem_row = await conn.fetchrow(
                    """
                    SELECT
                        r.id, r.status, r.category, r.observed_at, r.created_at,
                        extensions.ST_Y(r.location_public::extensions.geometry) AS public_lat,
                        extensions.ST_X(r.location_public::extensions.geometry) AS public_lng,
                        cr.cluster_id
                    FROM public.reports r
                    LEFT JOIN public.cluster_reports cr ON cr.report_id = r.id
                    WHERE r.user_id = $1 AND r.idempotency_key = $2
                    FOR UPDATE OF r
                    """,
                    user_id,
                    idempotency_key,
                )
                if idem_row is not None and idem_row["status"] in FINALIZED_REPORT_STATUSES:
                    if idem_row["id"] != report_id:
                        raise AppError(
                            code="REPORT_CONFLICT",
                            message="Idempotency key already used for a different report.",
                            status_code=409,
                        )
                    return self._format_finalized(idem_row), True

                target = await conn.fetchrow(
                    """
                    SELECT id, user_id, idempotency_key, status, reportability, requires_human_review
                    FROM public.reports
                    WHERE id = $1
                    FOR UPDATE
                    """,
                    report_id,
                )
                if target is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Report not found.",
                        status_code=404,
                    )
                if target["user_id"] != user_id:
                    raise AppError(
                        code="FORBIDDEN",
                        message="Only the report owner can finalize this report.",
                        status_code=403,
                    )
                if target["status"] in FINALIZED_REPORT_STATUSES:
                    if target["idempotency_key"] == str(idempotency_key):
                        replay_row = await conn.fetchrow(
                            """
                            SELECT
                                r.id, r.status, r.category, r.observed_at, r.created_at,
                                extensions.ST_Y(r.location_public::extensions.geometry) AS public_lat,
                                extensions.ST_X(r.location_public::extensions.geometry) AS public_lng,
                                cr.cluster_id
                            FROM public.reports r
                            LEFT JOIN public.cluster_reports cr ON cr.report_id = r.id
                            WHERE r.id = $1
                            """,
                            report_id,
                        )
                        return self._format_finalized(replay_row), True
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="Report already submitted with a different idempotency key.",
                        status_code=409,
                    )
                if target["status"] not in ("awaiting_user_review", "processing_failed"):
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="Report cannot be finalized from its current status.",
                        status_code=409,
                    )

                next_status, should_cluster = _resolve_finalized_status(
                    reportability=target["reportability"],
                    requires_human_review=bool(target["requires_human_review"]),
                    request_human_review=request_human_review,
                )

                await conn.execute("SELECT pg_catalog.pg_advisory_xact_lock($1)", lock_key)

                updated = await conn.fetchrow(
                    """
                    UPDATE public.reports
                    SET idempotency_key = $2,
                        category = $3,
                        user_description = $4,
                        status = $5,
                        location_exact = extensions.ST_SetSRID(extensions.ST_MakePoint($6, $7), 4326)::extensions.geography,
                        location_public = extensions.ST_SetSRID(extensions.ST_MakePoint($8, $9), 4326)::extensions.geography,
                        location_source = $10,
                        location_accuracy_m = $11,
                        observed_at = $12
                    WHERE id = $1
                    RETURNING
                        id, status, category, observed_at, created_at,
                        extensions.ST_Y(location_public::extensions.geometry) AS public_lat,
                        extensions.ST_X(location_public::extensions.geometry) AS public_lng
                    """,
                    report_id,
                    idempotency_key,
                    category,
                    user_description,
                    next_status,
                    longitude,
                    latitude,
                    public_lng,
                    public_lat,
                    location_source,
                    location_accuracy_m,
                    observed_at,
                )
                await conn.execute(
                    """
                    INSERT INTO public.report_status_events (
                        report_id, from_status, to_status, actor_id
                    )
                    VALUES ($1, $2, $3, $4)
                    """,
                    report_id,
                    target["status"],
                    next_status,
                    user_id,
                )

                cluster_id: UUID | None = None
                if should_cluster:
                    cluster_id = await self._evaluate_and_persist_cluster(
                        conn=conn,
                        report_id=report_id,
                        longitude=longitude,
                        latitude=latitude,
                        observed_at=observed_at,
                        settings=settings,
                    )

        payload = self._format_finalized(updated, cluster_id=cluster_id)
        return payload, False

    def _format_finalized(
        self, row: asyncpg.Record, *, cluster_id: UUID | None = None
    ) -> dict[str, Any]:
        resolved_cluster_id = cluster_id if cluster_id is not None else row.get("cluster_id")
        return {
            "id": row["id"],
            "status": row["status"],
            "category": row["category"],
            "public_location": {
                "latitude": float(row["public_lat"]),
                "longitude": float(row["public_lng"]),
            },
            "observed_at": row["observed_at"],
            "created_at": row["created_at"],
            "cluster_id": resolved_cluster_id,
        }

    async def _evaluate_and_persist_cluster(
        self,
        *,
        conn: asyncpg.Connection,
        report_id: UUID,
        longitude: float,
        latitude: float,
        observed_at: datetime,
        settings: Settings,
    ) -> UUID | None:
        """Run spatial-temporal clustering, risk assessment, and alert creation in-tx."""
        nearby_rows = await conn.fetch(
            """
            SELECT
                id,
                user_id,
                idempotency_key,
                category,
                observed_at,
                created_at,
                extensions.ST_Y(location_exact::extensions.geometry) AS latitude_exact,
                extensions.ST_X(location_exact::extensions.geometry) AS longitude_exact
            FROM public.reports
            WHERE status = ANY($6::text[])
              AND extensions.ST_DWithin(
                  location_exact,
                  extensions.ST_SetSRID(extensions.ST_MakePoint($1, $2), 4326)::extensions.geography,
                  $3
              )
              AND observed_at >= $4 - ($5 * interval '1 hour')
              AND observed_at <= $4 + ($5 * interval '1 hour')
            """,
            longitude,
            latitude,
            float(settings.CLUSTER_RADIUS_METRES),
            observed_at,
            settings.CLUSTER_WINDOW_HOURS,
            list(CLUSTER_ELIGIBLE_REPORT_STATUSES),
        )
        points = [
            ReportPoint(
                report_id=r["id"],
                user_id=r["user_id"],
                idempotency_key=r["idempotency_key"],
                category=r["category"],
                latitude_exact=float(r["latitude_exact"]),
                longitude_exact=float(r["longitude_exact"]),
                observed_at=r["observed_at"],
                created_at=r["created_at"],
            )
            for r in nearby_rows
        ]
        clusters = cluster_reports(points, settings)
        target_cluster: ClusterResult | None = next(
            (c for c in clusters if report_id in c.report_ids), None
        )
        if target_cluster is None:
            return None

        existing_cluster_id = await conn.fetchval(
            """
            SELECT ic.id
            FROM public.incident_clusters ic
            JOIN public.cluster_reports cr ON cr.cluster_id = ic.id
            WHERE cr.report_id = ANY($1::uuid[])
              AND ic.status <> 'stale'
            ORDER BY ic.updated_at DESC
            LIMIT 1
            FOR UPDATE OF ic
            """,
            target_cluster.report_ids,
        )

        center_lat, center_lng = target_cluster.center_public
        if existing_cluster_id is not None:
            cluster_id = existing_cluster_id
            await conn.execute(
                """
                UPDATE public.incident_clusters
                SET status = $2,
                    primary_category = $3,
                    center_public = extensions.ST_SetSRID(extensions.ST_MakePoint($4, $5), 4326)::extensions.geography,
                    extent_radius_m = $6,
                    report_count = $7,
                    distinct_user_count = $8,
                    started_at = $9,
                    last_observed_at = $10,
                    rule_version = $11
                WHERE id = $1
                """,
                cluster_id,
                target_cluster.status,
                target_cluster.primary_category,
                center_lng,
                center_lat,
                target_cluster.extent_radius_m,
                target_cluster.report_count,
                target_cluster.distinct_user_count,
                target_cluster.started_at,
                target_cluster.last_observed_at,
                RULE_VERSION,
            )
        else:
            cluster_id = await conn.fetchval(
                """
                INSERT INTO public.incident_clusters (
                    status, primary_category, center_public, extent_radius_m,
                    report_count, distinct_user_count, started_at, last_observed_at, rule_version
                )
                VALUES (
                    $1, $2,
                    extensions.ST_SetSRID(extensions.ST_MakePoint($3, $4), 4326)::extensions.geography,
                    $5, $6, $7, $8, $9, $10
                )
                RETURNING id
                """,
                target_cluster.status,
                target_cluster.primary_category,
                center_lng,
                center_lat,
                target_cluster.extent_radius_m,
                target_cluster.report_count,
                target_cluster.distinct_user_count,
                target_cluster.started_at,
                target_cluster.last_observed_at,
                RULE_VERSION,
            )

        for member_id in target_cluster.report_ids:
            reason = target_cluster.relationship_reasons.get(member_id, "same_category_within_radius")
            await conn.execute(
                """
                INSERT INTO public.cluster_reports (cluster_id, report_id, relationship_reason)
                VALUES ($1, $2, $3)
                ON CONFLICT (cluster_id, report_id) DO UPDATE
                SET relationship_reason = EXCLUDED.relationship_reason
                """,
                cluster_id,
                member_id,
                reason,
            )

        assessment = assess_cluster_risk(target_cluster, points, settings)
        await conn.execute(
            """
            UPDATE public.risk_assessments
            SET is_current = false
            WHERE cluster_id = $1 AND is_current = true
            """,
            cluster_id,
        )
        assessment_id = await conn.fetchval(
            """
            INSERT INTO public.risk_assessments (
                cluster_id, priority, rationale, evidence_json, limitations, rule_version, is_current
            )
            VALUES ($1, $2, $3, $4::jsonb, $5::jsonb, $6, true)
            RETURNING id
            """,
            cluster_id,
            assessment.priority,
            assessment.rationale,
            json.dumps(assessment.evidence_json),
            json.dumps(assessment.limitations),
            assessment.rule_version,
        )

        if target_cluster.status == "active" and assessment.priority != "insufficient_evidence":
            pref_rows = await conn.fetch(
                """
                SELECT
                    user_id,
                    alerts_enabled,
                    radius_m,
                    categories,
                    extensions.ST_Y(home_location_approx::extensions.geometry) AS home_lat,
                    extensions.ST_X(home_location_approx::extensions.geometry) AS home_lng
                FROM public.notification_preferences
                WHERE alerts_enabled = true
                  AND home_location_approx IS NOT NULL
                """
            )
            prefs = [
                NotificationPreference(
                    user_id=row["user_id"],
                    alerts_enabled=bool(row["alerts_enabled"]),
                    home_latitude=float(row["home_lat"]),
                    home_longitude=float(row["home_lng"]),
                    radius_m=int(row["radius_m"]),
                    categories=_decode_json(row["categories"], []),
                )
                for row in pref_rows
            ]
            recent_rows = await conn.fetch(
                """
                SELECT user_id, cluster_id, created_at
                FROM public.notifications
                WHERE cluster_id = $1
                  AND created_at >= now() - ($2 * interval '1 hour')
                """,
                cluster_id,
                settings.ALERT_SUPPRESSION_HOURS,
            )
            recent = [
                RecentAlert(
                    user_id=row["user_id"],
                    cluster_id=row["cluster_id"],
                    sent_at=row["created_at"],
                )
                for row in recent_rows
            ]
            now = datetime.now(timezone.utc)
            candidates = evaluate_alert_candidates(
                target_cluster,
                assessment,
                prefs,
                recent,
                settings,
                now,
                cluster_id=cluster_id,
            )
            for candidate in candidates:
                await conn.execute(
                    """
                    INSERT INTO public.notifications (
                        user_id, assessment_id, cluster_id, title, body, status
                    )
                    VALUES ($1, $2, $3, $4, $5, 'unread')
                    ON CONFLICT (user_id, cluster_id, assessment_id) DO NOTHING
                    """,
                    candidate.user_id,
                    assessment_id,
                    cluster_id,
                    candidate.title,
                    candidate.body,
                )

        return cluster_id

    async def list_nearby_reports(
        self,
        *,
        min_lat: float,
        min_lng: float,
        max_lat: float,
        max_lng: float,
        limit: int,
    ) -> list[dict[str, Any]]:
        """List public-safe submitted reports within a bounding box."""
        query = """
            SELECT
                id,
                category,
                status,
                observed_at,
                created_at,
                extensions.ST_Y(location_public::extensions.geometry) AS public_lat,
                extensions.ST_X(location_public::extensions.geometry) AS public_lng
            FROM public.reports
            WHERE status = ANY($6::text[])
              AND extensions.ST_Intersects(
                  location_public::extensions.geometry,
                  extensions.ST_MakeEnvelope($1, $2, $3, $4, 4326)
              )
            ORDER BY observed_at DESC
            LIMIT $5
        """
        async with self._pool.acquire(timeout=5) as conn:
            rows = await conn.fetch(
                query,
                min_lng,
                min_lat,
                max_lng,
                max_lat,
                limit,
                list(CLUSTER_ELIGIBLE_REPORT_STATUSES),
            )
        return [dict(row) for row in rows]

    async def get_map_features(
        self,
        *,
        min_lat: float,
        min_lng: float,
        max_lat: float,
        max_lng: float,
        categories: list[str] | None,
        priorities: list[str] | None,
        hours: int | None,
        limit: int,
    ) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
        """Fetch persisted hotspot zones and submitted report markers for a bounded viewport."""
        hotspot_query = """
            SELECT
                ic.id,
                ic.primary_category,
                ic.extent_radius_m,
                ic.report_count,
                ic.updated_at,
                ic.remediation_status,
                ic.requires_reassessment,
                cp.id AS active_cleanup_project_id,
                ra.priority,
                ra.evidence_json,
                extensions.ST_Y(ic.center_public::extensions.geometry) AS public_lat,
                extensions.ST_X(ic.center_public::extensions.geometry) AS public_lng
            FROM public.incident_clusters ic
            JOIN public.risk_assessments ra
              ON ra.cluster_id = ic.id AND ra.is_current = true
            LEFT JOIN public.cleanup_projects cp
              ON cp.cluster_id = ic.id
             AND cp.project_status IN ('draft', 'open_for_registration', 'in_progress')
             AND cp.funding_status <> 'rejected'
            WHERE ic.status = ANY($9::text[])
              AND extensions.ST_Intersects(
                  ic.center_public::extensions.geometry,
                  extensions.ST_MakeEnvelope($1, $2, $3, $4, 4326)
              )
              AND ($5::text[] IS NULL OR ic.primary_category = ANY($5::text[]))
              AND ($6::text[] IS NULL OR ra.priority = ANY($6::text[]))
              AND ($7::int IS NULL OR ic.last_observed_at >= now() - ($7 * interval '1 hour'))
            ORDER BY ic.last_observed_at DESC
            LIMIT $8
        """
        report_query = """
            SELECT
                id,
                category,
                status,
                observed_at,
                extensions.ST_Y(location_public::extensions.geometry) AS public_lat,
                extensions.ST_X(location_public::extensions.geometry) AS public_lng
            FROM public.reports
            WHERE status = ANY($8::text[])
              AND extensions.ST_Intersects(
                  location_public::extensions.geometry,
                  extensions.ST_MakeEnvelope($1, $2, $3, $4, 4326)
              )
              AND ($5::text[] IS NULL OR category = ANY($5::text[]))
              AND ($6::int IS NULL OR observed_at >= now() - ($6 * interval '1 hour'))
            ORDER BY observed_at DESC
            LIMIT $7
        """
        async with self._pool.acquire(timeout=5) as conn:
            hotspot_rows = await conn.fetch(
                hotspot_query,
                min_lng,
                min_lat,
                max_lng,
                max_lat,
                categories,
                priorities,
                hours,
                limit,
                list(MAP_VISIBLE_CLUSTER_STATUSES),
            )
            report_rows = await conn.fetch(
                report_query,
                min_lng,
                min_lat,
                max_lng,
                max_lat,
                categories,
                hours,
                limit,
                list(CLUSTER_ELIGIBLE_REPORT_STATUSES),
            )
        hotspots = []
        for row in hotspot_rows:
            item = dict(row)
            item["evidence_json"] = _decode_json(item.get("evidence_json"), {})
            hotspots.append(item)
        return hotspots, [dict(row) for row in report_rows]

    async def get_hotspot_detail(self, *, hotspot_id: UUID) -> dict[str, Any] | None:
        """Fetch public-safe hotspot detail with current risk assessment and report IDs."""
        query = """
            SELECT
                ic.id,
                ic.status,
                ic.primary_category,
                ic.extent_radius_m,
                ic.report_count,
                ic.distinct_user_count,
                ic.started_at,
                ic.last_observed_at,
                ic.remediation_status,
                ic.requires_reassessment,
                cp.id AS active_cleanup_project_id,
                extensions.ST_Y(ic.center_public::extensions.geometry) AS public_lat,
                extensions.ST_X(ic.center_public::extensions.geometry) AS public_lng,
                ra.priority,
                ra.rationale,
                ra.limitations
            FROM public.incident_clusters ic
            JOIN public.risk_assessments ra
              ON ra.cluster_id = ic.id AND ra.is_current = true
            LEFT JOIN public.cleanup_projects cp
              ON cp.cluster_id = ic.id
             AND cp.project_status IN ('draft', 'open_for_registration', 'in_progress')
             AND cp.funding_status <> 'rejected'
            WHERE ic.id = $1
        """
        async with self._pool.acquire(timeout=5) as conn:
            row = await conn.fetchrow(query, hotspot_id)
            if row is None:
                return None
            report_rows = await conn.fetch(
                """
                SELECT report_id
                FROM public.cluster_reports
                WHERE cluster_id = $1
                ORDER BY report_id
                """,
                hotspot_id,
            )
        data = dict(row)
        data["limitations"] = _decode_json(data.get("limitations"), [])
        data["report_ids"] = [r["report_id"] for r in report_rows]
        return data

    async def list_user_alerts(self, *, user_id: UUID, limit: int = 50) -> list[dict[str, Any]]:
        """List in-app notifications for the authenticated user."""
        query = """
            SELECT id, cluster_id, assessment_id, title, body, status, created_at, read_at
            FROM public.notifications
            WHERE user_id = $1
            ORDER BY created_at DESC
            LIMIT $2
        """
        async with self._pool.acquire(timeout=5) as conn:
            rows = await conn.fetch(query, user_id, limit)
        return [dict(row) for row in rows]

    async def mark_alert_read(self, *, alert_id: UUID, user_id: UUID) -> dict[str, Any] | None:
        """Mark an owner-scoped notification as read."""
        query = """
            UPDATE public.notifications
            SET status = 'read',
                read_at = COALESCE(read_at, now())
            WHERE id = $1 AND user_id = $2
            RETURNING id, cluster_id, assessment_id, title, body, status, created_at, read_at
        """
        async with self._pool.acquire(timeout=5) as conn:
            row = await conn.fetchrow(query, alert_id, user_id)
        return dict(row) if row is not None else None

    async def get_alert_preferences(self, user_id: UUID) -> dict[str, Any] | None:
        """Fetch saved opt-in proximity alert preferences for a user, if configured."""
        query = """
            SELECT
                user_id,
                alerts_enabled,
                extensions.ST_Y(home_location_approx::extensions.geometry) AS approx_lat,
                extensions.ST_X(home_location_approx::extensions.geometry) AS approx_lng,
                radius_m,
                categories,
                updated_at
            FROM public.notification_preferences
            WHERE user_id = $1
        """
        async with self._pool.acquire(timeout=5) as conn:
            row = await conn.fetchrow(query, user_id)
        if row is None:
            return None
        data = dict(row)
        data["categories"] = _decode_json(data.get("categories"), [])
        return data

    async def upsert_alert_preferences(
        self,
        *,
        user_id: UUID,
        alerts_enabled: bool,
        home_latitude: float | None,
        home_longitude: float | None,
        radius_m: int,
        categories: list[str],
        settings: Settings,
    ) -> dict[str, Any]:
        """Upsert opt-in proximity alert preferences with generalized home location."""
        if (home_latitude is None) != (home_longitude is None):
            raise AppError(
                code="VALIDATION_ERROR",
                message="Both home_latitude and home_longitude must be provided together.",
                status_code=422,
            )
        if alerts_enabled and (home_latitude is None or home_longitude is None):
            raise AppError(
                code="VALIDATION_ERROR",
                message="Home location is required when enabling proximity alerts.",
                status_code=422,
            )

        approx_lat: float | None = None
        approx_lng: float | None = None
        if home_latitude is not None and home_longitude is not None:
            approx_lat, approx_lng = generalize_coordinates(
                home_latitude, home_longitude, settings.PUBLIC_LOCATION_GRID_METRES
            )

        query = """
            INSERT INTO public.notification_preferences (
                user_id, alerts_enabled, home_location_approx, radius_m, categories
            )
            VALUES (
                $1, $2,
                CASE
                    WHEN $3::double precision IS NOT NULL AND $4::double precision IS NOT NULL
                    THEN extensions.ST_SetSRID(extensions.ST_MakePoint($4, $3), 4326)::extensions.geography
                    ELSE NULL
                END,
                $5, $6::jsonb
            )
            ON CONFLICT (user_id) DO UPDATE
            SET alerts_enabled = EXCLUDED.alerts_enabled,
                home_location_approx = EXCLUDED.home_location_approx,
                radius_m = EXCLUDED.radius_m,
                categories = EXCLUDED.categories
            RETURNING
                user_id, alerts_enabled, radius_m, categories, updated_at,
                extensions.ST_Y(home_location_approx::extensions.geometry) AS approx_lat,
                extensions.ST_X(home_location_approx::extensions.geometry) AS approx_lng
        """
        try:
            async with self._pool.acquire(timeout=5) as conn:
                row = await conn.fetchrow(
                    query,
                    user_id,
                    alerts_enabled,
                    approx_lat,
                    approx_lng,
                    radius_m,
                    json.dumps(categories),
                )
        except asyncpg.ForeignKeyViolationError as exc:
            raise AppError(
                code="VALIDATION_ERROR",
                message=PROFILE_REQUIRED_MESSAGE,
                status_code=422,
            ) from exc

        data = dict(row)
        data["categories"] = _decode_json(data.get("categories"), [])
        return data

    async def _require_ngo_member(
        self,
        conn: asyncpg.Connection,
        *,
        ngo_id: UUID,
        user_id: UUID,
        require_approved_ngo: bool = False,
    ) -> str:
        """Ensure user_id is a member of ngo_id (and optionally that NGO is approved)."""
        row = await conn.fetchrow(
            """
            SELECT nm.member_role, np.verification_status
            FROM public.ngo_partners np
            LEFT JOIN public.ngo_members nm
              ON nm.ngo_id = np.id AND nm.user_id = $2
            WHERE np.id = $1
            """,
            ngo_id,
            user_id,
        )
        if row is None or row["member_role"] is None:
            raise AppError(
                code="FORBIDDEN",
                message="Approved NGO membership is required for this action.",
                status_code=403,
            )
        if require_approved_ngo and row["verification_status"] != "approved":
            raise AppError(
                code="FORBIDDEN",
                message="NGO partner must be approved before proposing cleanups.",
                status_code=403,
            )
        return str(row["member_role"])

    @staticmethod
    def _format_cleanup_project(row: asyncpg.Record) -> dict[str, Any]:
        return {
            "id": row["id"],
            "cluster_id": row["cluster_id"],
            "ngo_id": row["ngo_id"],
            "ngo_name": row["ngo_name"],
            "title": row["title"],
            "public_location": {
                "latitude": float(row["public_lat"]),
                "longitude": float(row["public_lng"]),
            },
            "scheduled_start": row["scheduled_start"],
            "scheduled_end": row["scheduled_end"],
            "safety_requirements": row["safety_requirements"],
            "participant_roles": _decode_json(row["participant_roles_json"], []),
            "budget_inr": float(row["budget_inr"]),
            "funding_status": row["funding_status"],
            "project_status": row["project_status"],
            "overlap_review_required": bool(row["overlap_review_required"]),
            "remediation_status": row["remediation_status"],
            "user_is_original_reporter": bool(row["user_is_original_reporter"]),
            "created_at": row["created_at"],
        }

    async def verify_report(
        self,
        *,
        report_id: UUID,
        reviewer_user_id: UUID,
        decision: str,
        inspection_notes: str | None,
        ngo_id: UUID | None,
        settings: Settings,
    ) -> dict[str, Any]:
        """Record human/NGO verification and cluster verified reports."""
        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                role_rows = await conn.fetch(
                    """
                    SELECT role
                    FROM public.user_roles
                    WHERE user_id = $1
                      AND role IN ('ngo_staff', 'reviewer', 'admin')
                    """,
                    reviewer_user_id,
                )
                roles = {r["role"] for r in role_rows}
                ngo_rows = await conn.fetch(
                    """
                    SELECT nm.ngo_id
                    FROM public.ngo_members nm
                    JOIN public.ngo_partners np ON np.id = nm.ngo_id
                    WHERE nm.user_id = $1
                      AND np.verification_status = 'approved'
                    """,
                    reviewer_user_id,
                )
                approved_ngo_ids = {r["ngo_id"] for r in ngo_rows}

                if not roles and not approved_ngo_ids:
                    raise AppError(
                        code="FORBIDDEN",
                        message="NGO staff or reviewer role required to verify reports.",
                        status_code=403,
                    )

                if ngo_id is not None:
                    ngo_status = await conn.fetchval(
                        "SELECT verification_status FROM public.ngo_partners WHERE id = $1",
                        ngo_id,
                    )
                    if ngo_status != "approved":
                        raise AppError(
                            code="FORBIDDEN",
                            message="Verification NGO partner is not approved.",
                            status_code=403,
                        )
                    if not ({"reviewer", "admin"} & roles) and ngo_id not in approved_ngo_ids:
                        raise AppError(
                            code="FORBIDDEN",
                            message="Reviewer does not belong to the specified NGO partner.",
                            status_code=403,
                        )

                report = await conn.fetchrow(
                    """
                    SELECT
                        id, user_id, status, observed_at,
                        extensions.ST_Y(location_exact::extensions.geometry) AS exact_lat,
                        extensions.ST_X(location_exact::extensions.geometry) AS exact_lng
                    FROM public.reports
                    WHERE id = $1
                    FOR UPDATE
                    """,
                    report_id,
                )
                if report is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Report not found.",
                        status_code=404,
                    )
                if report["status"] in (
                    "upload_pending",
                    "uploaded",
                    "analysis_pending",
                    "awaiting_user_review",
                    "processing_failed",
                    "rejected_by_validation",
                ):
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="Report must be finalized before verification.",
                        status_code=409,
                    )

                await conn.execute(
                    """
                    INSERT INTO public.report_verifications (
                        report_id, reviewer_user_id, ngo_id, decision, inspection_notes
                    )
                    VALUES ($1, $2, $3, $4, $5)
                    """,
                    report_id,
                    reviewer_user_id,
                    ngo_id,
                    decision,
                    inspection_notes,
                )

                next_status = (
                    "verified"
                    if decision == "verified"
                    else "rejected"
                    if decision == "rejected"
                    else "pending_human_review"
                )
                await conn.execute(
                    "UPDATE public.reports SET status = $2 WHERE id = $1",
                    report_id,
                    next_status,
                )
                await conn.execute(
                    """
                    INSERT INTO public.report_status_events (
                        report_id, from_status, to_status, actor_id
                    )
                    VALUES ($1, $2, $3, $4)
                    """,
                    report_id,
                    report["status"],
                    next_status,
                    reviewer_user_id,
                )

                cluster_id: UUID | None = None
                if decision == "verified":
                    cluster_id = await self._evaluate_and_persist_cluster(
                        conn=conn,
                        report_id=report_id,
                        longitude=float(report["exact_lng"]),
                        latitude=float(report["exact_lat"]),
                        observed_at=report["observed_at"],
                        settings=settings,
                    )

                await self.recalculate_user_badges(report["user_id"], conn=conn)

        return {
            "report_id": report_id,
            "status": next_status,
            "decision": decision,
            "cluster_id": cluster_id,
        }

    async def list_cleanup_projects(
        self, *, user_id: UUID, limit: int = 50
    ) -> list[dict[str, Any]]:
        """List public-safe cleanup projects with original-reporter indicator."""
        query = """
            SELECT
                cp.id, cp.cluster_id, cp.ngo_id, np.name AS ngo_name, cp.title,
                extensions.ST_Y(cp.location_public::extensions.geometry) AS public_lat,
                extensions.ST_X(cp.location_public::extensions.geometry) AS public_lng,
                cp.scheduled_start, cp.scheduled_end, cp.safety_requirements,
                cp.participant_roles_json, cp.budget_inr, cp.funding_status,
                cp.project_status, cp.overlap_review_required, ic.remediation_status,
                EXISTS (
                    SELECT 1
                    FROM public.cluster_reports cr
                    JOIN public.reports r ON r.id = cr.report_id
                    WHERE cr.cluster_id = cp.cluster_id
                      AND r.user_id = $1
                ) AS user_is_original_reporter,
                cp.created_at
            FROM public.cleanup_projects cp
            JOIN public.ngo_partners np ON np.id = cp.ngo_id
            JOIN public.incident_clusters ic ON ic.id = cp.cluster_id
            ORDER BY cp.created_at DESC
            LIMIT $2
        """
        async with self._pool.acquire(timeout=5) as conn:
            rows = await conn.fetch(query, user_id, limit)
        return [self._format_cleanup_project(row) for row in rows]

    async def get_cleanup_project(
        self, *, project_id: UUID, user_id: UUID
    ) -> dict[str, Any] | None:
        """Fetch a single public-safe cleanup project by ID."""
        query = """
            SELECT
                cp.id, cp.cluster_id, cp.ngo_id, np.name AS ngo_name, cp.title,
                extensions.ST_Y(cp.location_public::extensions.geometry) AS public_lat,
                extensions.ST_X(cp.location_public::extensions.geometry) AS public_lng,
                cp.scheduled_start, cp.scheduled_end, cp.safety_requirements,
                cp.participant_roles_json, cp.budget_inr, cp.funding_status,
                cp.project_status, cp.overlap_review_required, ic.remediation_status,
                EXISTS (
                    SELECT 1
                    FROM public.cluster_reports cr
                    JOIN public.reports r ON r.id = cr.report_id
                    WHERE cr.cluster_id = cp.cluster_id
                      AND r.user_id = $1
                ) AS user_is_original_reporter,
                cp.created_at
            FROM public.cleanup_projects cp
            JOIN public.ngo_partners np ON np.id = cp.ngo_id
            JOIN public.incident_clusters ic ON ic.id = cp.cluster_id
            WHERE cp.id = $2
        """
        async with self._pool.acquire(timeout=5) as conn:
            row = await conn.fetchrow(query, user_id, project_id)
        return self._format_cleanup_project(row) if row is not None else None

    async def create_cleanup_project(
        self,
        *,
        user_id: UUID,
        cluster_id: UUID,
        ngo_id: UUID,
        title: str,
        scheduled_start: datetime,
        scheduled_end: datetime,
        safety_requirements: str,
        participant_roles: list[dict[str, Any]],
        budget_inr: float,
        settings: Settings,
    ) -> dict[str, Any]:
        """Create a proposed NGO cleanup project with duplicate and overlap checks."""
        if scheduled_end <= scheduled_start:
            raise AppError(
                code="VALIDATION_ERROR",
                message="scheduled_end must be after scheduled_start.",
                status_code=422,
            )

        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                await self._require_ngo_member(
                    conn, ngo_id=ngo_id, user_id=user_id, require_approved_ngo=True
                )

                cluster = await conn.fetchrow(
                    """
                    SELECT
                        id, status,
                        extensions.ST_Y(center_public::extensions.geometry) AS public_lat,
                        extensions.ST_X(center_public::extensions.geometry) AS public_lng
                    FROM public.incident_clusters
                    WHERE id = $1
                    FOR UPDATE
                    """,
                    cluster_id,
                )
                if cluster is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Incident cluster not found.",
                        status_code=404,
                    )
                if cluster["status"] not in ("active", "ngo_approved"):
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="Cluster is not eligible for a cleanup project.",
                        status_code=409,
                    )

                existing_active = await conn.fetchval(
                    """
                    SELECT id
                    FROM public.cleanup_projects
                    WHERE cluster_id = $1
                      AND project_status IN ('draft', 'open_for_registration', 'in_progress')
                      AND funding_status <> 'rejected'
                    LIMIT 1
                    """,
                    cluster_id,
                )
                if existing_active is not None:
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="An active or proposed cleanup project already exists for this cluster.",
                        status_code=409,
                    )

                public_lat = float(cluster["public_lat"])
                public_lng = float(cluster["public_lng"])
                overlap_required = bool(
                    await conn.fetchval(
                        """
                        SELECT EXISTS (
                            SELECT 1
                            FROM public.cleanup_projects cp
                            WHERE cp.cluster_id <> $1
                              AND cp.project_status IN ('draft', 'open_for_registration', 'in_progress')
                              AND cp.funding_status <> 'rejected'
                              AND extensions.ST_DWithin(
                                  cp.location_public,
                                  extensions.ST_SetSRID(extensions.ST_MakePoint($2, $3), 4326)::extensions.geography,
                                  $4
                              )
                        )
                        """,
                        cluster_id,
                        public_lng,
                        public_lat,
                        float(settings.CLUSTER_RADIUS_METRES),
                    )
                )

                try:
                    project_id = await conn.fetchval(
                        """
                        INSERT INTO public.cleanup_projects (
                            cluster_id, ngo_id, created_by, title, location_public,
                            scheduled_start, scheduled_end, safety_requirements,
                            participant_roles_json, budget_inr, overlap_review_required
                        )
                        VALUES (
                            $1, $2, $3, $4,
                            extensions.ST_SetSRID(extensions.ST_MakePoint($5, $6), 4326)::extensions.geography,
                            $7, $8, $9, $10::jsonb, $11, $12
                        )
                        RETURNING id
                        """,
                        cluster_id,
                        ngo_id,
                        user_id,
                        title,
                        public_lng,
                        public_lat,
                        scheduled_start,
                        scheduled_end,
                        safety_requirements,
                        json.dumps(participant_roles),
                        budget_inr,
                        overlap_required,
                    )
                except asyncpg.UniqueViolationError as exc:
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="An active or proposed cleanup project already exists for this cluster.",
                        status_code=409,
                    ) from exc

                await conn.execute(
                    """
                    UPDATE public.incident_clusters
                    SET remediation_status = 'cleanup_proposed'
                    WHERE id = $1
                    """,
                    cluster_id,
                )

        created = await self.get_cleanup_project(project_id=project_id, user_id=user_id)
        if created is None:
            raise AppError(
                code="INTERNAL_ERROR",
                message="Created cleanup project could not be reloaded.",
                status_code=500,
            )
        return created

    async def approve_cleanup_funding(
        self, *, project_id: UUID, approver_user_id: UUID
    ) -> dict[str, Any]:
        """Approve funding independently (reviewer/admin, non-creator, non-NGO-member)."""
        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                has_role = await conn.fetchval(
                    """
                    SELECT EXISTS (
                        SELECT 1
                        FROM public.user_roles
                        WHERE user_id = $1
                          AND role IN ('reviewer', 'admin')
                    )
                    """,
                    approver_user_id,
                )
                if not has_role:
                    raise AppError(
                        code="FORBIDDEN",
                        message="Reviewer or admin role required to approve cleanup funding.",
                        status_code=403,
                    )

                project = await conn.fetchrow(
                    """
                    SELECT
                        cp.id, cp.cluster_id, cp.ngo_id, cp.created_by,
                        cp.funding_status, cp.project_status, cp.overlap_review_required,
                        np.verification_status AS ngo_verification_status
                    FROM public.cleanup_projects cp
                    JOIN public.ngo_partners np ON np.id = cp.ngo_id
                    WHERE cp.id = $1
                    FOR UPDATE OF cp
                    """,
                    project_id,
                )
                if project is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Cleanup project not found.",
                        status_code=404,
                    )

                if project["created_by"] == approver_user_id:
                    raise AppError(
                        code="FORBIDDEN",
                        message="Project creator cannot approve their own cleanup funding.",
                        status_code=403,
                    )

                same_ngo = await conn.fetchval(
                    """
                    SELECT EXISTS (
                        SELECT 1
                        FROM public.ngo_members
                        WHERE ngo_id = $1 AND user_id = $2
                    )
                    """,
                    project["ngo_id"],
                    approver_user_id,
                )
                if same_ngo:
                    raise AppError(
                        code="FORBIDDEN",
                        message="NGO members cannot approve funding for their own NGO cleanup project.",
                        status_code=403,
                    )

                if project["ngo_verification_status"] != "approved":
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="Cleanup funding requires an approved NGO partner.",
                        status_code=409,
                    )
                if project["overlap_review_required"]:
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="Nearby cleanup overlap review must be resolved before funding approval.",
                        status_code=409,
                    )
                if project["funding_status"] != "proposed" or project["project_status"] != "draft":
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="Cleanup project is not in proposed draft state.",
                        status_code=409,
                    )

                await conn.execute(
                    """
                    UPDATE public.cleanup_projects
                    SET funding_status = 'funded',
                        project_status = 'open_for_registration',
                        approved_by = $2,
                        approved_at = now()
                    WHERE id = $1
                    """,
                    project_id,
                    approver_user_id,
                )
                await conn.execute(
                    """
                    UPDATE public.incident_clusters
                    SET remediation_status = 'funded',
                        status = 'ngo_approved'
                    WHERE id = $1
                    """,
                    project["cluster_id"],
                )

        updated = await self.get_cleanup_project(project_id=project_id, user_id=approver_user_id)
        if updated is None:
            raise AppError(
                code="INTERNAL_ERROR",
                message="Approved cleanup project could not be reloaded.",
                status_code=500,
            )
        return updated

    async def apply_for_cleanup(
        self,
        *,
        project_id: UUID,
        user_id: UUID,
        role_name: str,
        participation_type: str,
    ) -> dict[str, Any]:
        """Apply for a funded cleanup project; blocks paid roles for original reporters."""
        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                project = await conn.fetchrow(
                    """
                    SELECT id, cluster_id, project_status
                    FROM public.cleanup_projects
                    WHERE id = $1
                    """,
                    project_id,
                )
                if project is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Cleanup project not found.",
                        status_code=404,
                    )
                if project["project_status"] != "open_for_registration":
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="Cleanup project is not open for registration.",
                        status_code=409,
                    )

                is_original_reporter = bool(
                    await conn.fetchval(
                        """
                        SELECT EXISTS (
                            SELECT 1
                            FROM public.cluster_reports cr
                            JOIN public.reports r ON r.id = cr.report_id
                            WHERE cr.cluster_id = $1
                              AND r.user_id = $2
                        )
                        """,
                        project["cluster_id"],
                        user_id,
                    )
                )
                if is_original_reporter and participation_type == "paid":
                    raise AppError(
                        status_code=403,
                        code="FORBIDDEN",
                        message=(
                            "Original reporters cannot receive paid compensation for their own "
                            "reported incident; unpaid volunteer participation is allowed."
                        ),
                    )

                try:
                    row = await conn.fetchrow(
                        """
                        INSERT INTO public.cleanup_applications (
                            project_id, user_id, role_name, participation_type, is_original_reporter
                        )
                        VALUES ($1, $2, $3, $4, $5)
                        RETURNING
                            id, project_id, user_id, role_name, participation_type,
                            status, is_original_reporter, created_at
                        """,
                        project_id,
                        user_id,
                        role_name,
                        participation_type,
                        is_original_reporter,
                    )
                except asyncpg.UniqueViolationError as exc:
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="You have already applied for this cleanup project.",
                        status_code=409,
                    ) from exc
                except asyncpg.ForeignKeyViolationError as exc:
                    raise AppError(
                        code="VALIDATION_ERROR",
                        message=PROFILE_REQUIRED_MESSAGE,
                        status_code=422,
                    ) from exc
        return dict(row)

    async def decide_cleanup_application(
        self,
        *,
        project_id: UUID,
        app_id: UUID,
        actor_user_id: UUID,
        status: str,
    ) -> dict[str, Any]:
        """Select or reject a cleanup application as an NGO member."""
        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                ngo_id = await conn.fetchval(
                    "SELECT ngo_id FROM public.cleanup_projects WHERE id = $1",
                    project_id,
                )
                if ngo_id is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Cleanup project not found.",
                        status_code=404,
                    )
                await self._require_ngo_member(conn, ngo_id=ngo_id, user_id=actor_user_id)

                row = await conn.fetchrow(
                    """
                    UPDATE public.cleanup_applications
                    SET status = $3
                    WHERE id = $1 AND project_id = $2
                    RETURNING
                        id, project_id, user_id, role_name, participation_type,
                        status, is_original_reporter, created_at
                    """,
                    app_id,
                    project_id,
                    status,
                )
                if row is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Cleanup application not found.",
                        status_code=404,
                    )
        return dict(row)

    async def record_cleanup_attendance(
        self,
        *,
        project_id: UUID,
        actor_user_id: UUID,
        application_id: UUID,
        verified_hours: float,
        training_completed: bool,
        training_code: str | None = None,
        certificate_issued: bool,
        compensation_status: str,
        payout_amount_inr: float,
        payout_reference: str | None,
    ) -> dict[str, Any]:
        """Record supervisor-verified attendance, training, certificate, and compensation."""
        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                ngo_id = await conn.fetchval(
                    "SELECT ngo_id FROM public.cleanup_projects WHERE id = $1",
                    project_id,
                )
                if ngo_id is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Cleanup project not found.",
                        status_code=404,
                    )
                await self._require_ngo_member(conn, ngo_id=ngo_id, user_id=actor_user_id)

                app_row = await conn.fetchrow(
                    """
                    SELECT id, user_id, participation_type
                    FROM public.cleanup_applications
                    WHERE id = $1 AND project_id = $2
                    """,
                    application_id,
                    project_id,
                )
                if app_row is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Cleanup application not found.",
                        status_code=404,
                    )

                effective_comp_status = compensation_status
                effective_payout = payout_amount_inr
                if app_row["participation_type"] == "volunteer_unpaid":
                    effective_comp_status = "not_applicable"
                    effective_payout = 0.0

                row = await conn.fetchrow(
                    """
                    INSERT INTO public.cleanup_attendance_records (
                        application_id, project_id, user_id, verified_hours,
                        training_completed, training_code, certificate_issued,
                        verified_by_supervisor_id, compensation_status,
                        payout_amount_inr, payout_reference
                    )
                    VALUES ($1, $2, $3, $4, $5, $6, $7, $8, $9, $10, $11)
                    ON CONFLICT (application_id) DO UPDATE
                    SET verified_hours = EXCLUDED.verified_hours,
                        training_completed = EXCLUDED.training_completed,
                        training_code = EXCLUDED.training_code,
                        certificate_issued = EXCLUDED.certificate_issued,
                        verified_by_supervisor_id = EXCLUDED.verified_by_supervisor_id,
                        compensation_status = EXCLUDED.compensation_status,
                        payout_amount_inr = EXCLUDED.payout_amount_inr,
                        payout_reference = EXCLUDED.payout_reference
                    RETURNING
                        id, application_id, project_id, user_id, verified_hours,
                        training_completed, training_code, certificate_issued,
                        verified_by_supervisor_id, compensation_status,
                        payout_amount_inr, payout_reference, created_at
                    """,
                    application_id,
                    project_id,
                    app_row["user_id"],
                    verified_hours,
                    training_completed,
                    training_code,
                    certificate_issued,
                    actor_user_id,
                    effective_comp_status,
                    effective_payout,
                    payout_reference,
                )
                await self.recalculate_user_badges(app_row["user_id"], conn=conn)
        data = dict(row)
        data["verified_hours"] = float(data["verified_hours"])
        data["payout_amount_inr"] = float(data["payout_amount_inr"])
        return data

    async def complete_cleanup_project(
        self,
        *,
        project_id: UUID,
        actor_user_id: UUID,
        completion_notes: str,
        waste_handover_summary: str,
        after_media_storage_path: str | None,
    ) -> dict[str, Any]:
        """Mark cleanup completed and move cluster to reassessment_needed without downgrading risk."""
        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                project = await conn.fetchrow(
                    """
                    SELECT id, cluster_id, ngo_id, project_status
                    FROM public.cleanup_projects
                    WHERE id = $1
                    FOR UPDATE
                    """,
                    project_id,
                )
                if project is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Cleanup project not found.",
                        status_code=404,
                    )
                await self._require_ngo_member(
                    conn, ngo_id=project["ngo_id"], user_id=actor_user_id
                )

                if project["project_status"] in ("completed", "cancelled"):
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="Cleanup project is already completed or cancelled.",
                        status_code=409,
                    )

                await conn.execute(
                    """
                    INSERT INTO public.cleanup_completion_records (
                        project_id, cluster_id, completion_notes,
                        waste_handover_summary, after_media_storage_path,
                        reassessment_status, verified_by
                    )
                    VALUES ($1, $2, $3, $4, $5, 'pending_fresh_evidence', $6)
                    """,
                    project_id,
                    project["cluster_id"],
                    completion_notes,
                    waste_handover_summary,
                    after_media_storage_path,
                    actor_user_id,
                )
                await conn.execute(
                    """
                    UPDATE public.cleanup_projects
                    SET project_status = 'completed'
                    WHERE id = $1
                    """,
                    project_id,
                )
                await conn.execute(
                    """
                    UPDATE public.incident_clusters
                    SET status = 'reassessment_needed',
                        remediation_status = 'completed_pending_reassessment',
                        requires_reassessment = true
                    WHERE id = $1
                    """,
                    project["cluster_id"],
                )

                participant_rows = await conn.fetch(
                    """
                    SELECT DISTINCT user_id
                    FROM public.cleanup_attendance_records
                    WHERE project_id = $1
                    """,
                    project_id,
                )
                for p_row in participant_rows:
                    await self.recalculate_user_badges(p_row["user_id"], conn=conn)

        return {
            "project_id": project_id,
            "cluster_id": project["cluster_id"],
            "project_status": "completed",
            "remediation_status": "completed_pending_reassessment",
            "requires_reassessment": True,
        }

    async def ensure_user_not_restricted(
        self,
        *,
        user_id: UUID,
        blocked_action: str,
    ) -> None:
        """Raise 403 ACCOUNT_RESTRICTED if the user has an active, non-expired restriction."""
        query = """
            SELECT
                ar.id,
                ar.user_id,
                ar.violation_number,
                ar.reason,
                ar.restricted_from,
                ar.restricted_until,
                ar.manual_review_required,
                ar.status,
                ar.overturned_at,
                (
                    SELECT ra.status
                    FROM public.restriction_appeals ra
                    WHERE ra.restriction_id = ar.id
                    ORDER BY ra.created_at DESC
                    LIMIT 1
                ) AS appeal_status
            FROM public.account_restrictions ar
            WHERE ar.user_id = $1
              AND ar.status = 'active'
              AND ar.overturned_at IS NULL
            ORDER BY ar.restricted_until DESC
            LIMIT 1
        """
        async with self._pool.acquire(timeout=5) as conn:
            row = await conn.fetchrow(query, user_id)
        raise_if_restricted(
            dict(row) if row is not None else None,
            blocked_action,
            datetime.now(timezone.utc),
        )

    async def recalculate_user_badges(
        self,
        user_id: UUID,
        *,
        conn: asyncpg.Connection | None = None,
    ) -> list[str]:
        """Re-evaluate and sync all 13 non-monetary badges for user_id."""

        async def _run(c: asyncpg.Connection) -> list[str]:
            report_rows = await c.fetch(
                """
                SELECT
                    r.id AS report_id,
                    r.status,
                    aa.reportability,
                    (
                        SELECT cr.cluster_id
                        FROM public.cluster_reports cr
                        WHERE cr.report_id = r.id
                        ORDER BY cr.cluster_id
                        LIMIT 1
                    ) AS cluster_id
                FROM public.reports r
                LEFT JOIN LATERAL (
                    SELECT reportability
                    FROM public.ai_analyses
                    WHERE report_id = r.id
                    ORDER BY created_at DESC
                    LIMIT 1
                ) aa ON true
                WHERE r.user_id = $1
                """,
                user_id,
            )
            attendance_rows = await c.fetch(
                """
                SELECT
                    car.id,
                    car.application_id,
                    car.project_id,
                    car.verified_hours,
                    car.training_completed,
                    car.training_code,
                    cp.project_status
                FROM public.cleanup_attendance_records car
                JOIN public.cleanup_projects cp ON cp.id = car.project_id
                WHERE car.user_id = $1
                """,
                user_id,
            )
            result = evaluate_user_badges(
                [dict(r) for r in report_rows],
                [dict(a) for a in attendance_rows],
            )
            evidence_json = json.dumps(
                {
                    "verified_reports": result.verified_reports_count,
                    "completed_cleanups": result.completed_cleanups_count,
                }
            )
            for code in result.earned_codes:
                await c.execute(
                    """
                    INSERT INTO public.user_badges (
                        user_id, badge_code, earned_at, evidence_ref, revoked_at
                    )
                    VALUES ($1, $2, now(), $3::jsonb, NULL)
                    ON CONFLICT (user_id, badge_code) DO UPDATE
                    SET revoked_at = NULL,
                        evidence_ref = EXCLUDED.evidence_ref
                    """,
                    user_id,
                    code,
                    evidence_json,
                )
            if result.revoked_codes:
                await c.execute(
                    """
                    UPDATE public.user_badges
                    SET revoked_at = now()
                    WHERE user_id = $1
                      AND badge_code = ANY($2::text[])
                      AND revoked_at IS NULL
                    """,
                    user_id,
                    result.revoked_codes,
                )
            return result.earned_codes

        if conn is not None:
            return await _run(conn)
        async with self._pool.acquire(timeout=5) as acquired:
            async with acquired.transaction():
                return await _run(acquired)

    async def cancel_cleanup_application(
        self,
        *,
        project_id: UUID,
        user_id: UUID,
    ) -> dict[str, Any]:
        """Cancel a user's cleanup application before the cancellation deadline."""
        now = datetime.now(timezone.utc)
        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                row = await conn.fetchrow(
                    """
                    SELECT
                        ca.id, ca.project_id, ca.user_id, ca.role_name,
                        ca.participation_type, ca.status, ca.is_original_reporter,
                        ca.cancellation_deadline, ca.cancelled_at, ca.created_at,
                        cp.scheduled_start
                    FROM public.cleanup_applications ca
                    JOIN public.cleanup_projects cp ON cp.id = ca.project_id
                    WHERE ca.project_id = $1 AND ca.user_id = $2
                    FOR UPDATE
                    """,
                    project_id,
                    user_id,
                )
                if row is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Cleanup application not found.",
                        status_code=404,
                    )
                if row["status"] == "cancelled":
                    return dict(row)
                if row["status"] in ("attended", "completed", "no_show"):
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="Completed or attended applications cannot be cancelled.",
                        status_code=409,
                    )
                deadline = row["cancellation_deadline"] or row["scheduled_start"]
                if deadline is not None and now > deadline:
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="Cancellation deadline has passed.",
                        status_code=409,
                    )
                updated = await conn.fetchrow(
                    """
                    UPDATE public.cleanup_applications
                    SET status = 'cancelled',
                        cancelled_at = now()
                    WHERE id = $1
                    RETURNING
                        id, project_id, user_id, role_name, participation_type,
                        status, is_original_reporter, cancelled_at, created_at
                    """,
                    row["id"],
                )
        return dict(updated)

    async def submit_no_show_allegation(
        self,
        *,
        project_id: UUID,
        actor_user_id: UUID,
        application_id: UUID,
        reason: str,
        evidence_summary: str,
    ) -> dict[str, Any]:
        """Submit an NGO no-show allegation (never auto-restricts)."""
        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                project = await conn.fetchrow(
                    "SELECT id, cluster_id, ngo_id FROM public.cleanup_projects WHERE id = $1",
                    project_id,
                )
                if project is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Cleanup project not found.",
                        status_code=404,
                    )
                await self._require_ngo_member(
                    conn, ngo_id=project["ngo_id"], user_id=actor_user_id
                )

                app_row = await conn.fetchrow(
                    """
                    SELECT id, user_id, status, cancelled_at, cancellation_deadline
                    FROM public.cleanup_applications
                    WHERE id = $1 AND project_id = $2
                    FOR UPDATE
                    """,
                    application_id,
                    project_id,
                )
                if app_row is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Cleanup application not found.",
                        status_code=404,
                    )
                if app_row["status"] == "cancelled":
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="Cannot submit a no-show allegation for a cancelled application.",
                        status_code=409,
                    )

                try:
                    allegation = await conn.fetchrow(
                        """
                        INSERT INTO public.no_show_allegations (
                            application_id, project_id, user_id, ngo_id,
                            reported_by, reason, evidence_summary, status
                        )
                        VALUES ($1, $2, $3, $4, $5, $6, $7, 'alleged')
                        RETURNING
                            id, application_id, project_id, user_id, ngo_id,
                            reported_by, reason, evidence_summary, status, created_at
                        """,
                        application_id,
                        project_id,
                        app_row["user_id"],
                        project["ngo_id"],
                        actor_user_id,
                        reason,
                        evidence_summary,
                    )
                except asyncpg.UniqueViolationError as exc:
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="A no-show allegation already exists for this application.",
                        status_code=409,
                    ) from exc

                assessment_id = await conn.fetchval(
                    """
                    SELECT id
                    FROM public.risk_assessments
                    WHERE cluster_id = $1
                    ORDER BY assessed_at DESC
                    LIMIT 1
                    """,
                    project["cluster_id"],
                )
                if assessment_id is not None:
                    await conn.execute(
                        """
                        INSERT INTO public.notifications (
                            user_id, assessment_id, cluster_id, title, body, status
                        )
                        VALUES ($1, $2, $3, $4, $5, 'unread')
                        ON CONFLICT (user_id, cluster_id, assessment_id) DO NOTHING
                        """,
                        app_row["user_id"],
                        assessment_id,
                        project["cluster_id"],
                        "Cleanup attendance review notice",
                        "An NGO supervisor submitted a no-show report pending independent review.",
                    )
        return dict(allegation)

    async def _require_independent_moderator(
        self,
        conn: asyncpg.Connection,
        *,
        user_id: UUID,
        ngo_id: UUID | None,
        subject_user_id: UUID,
    ) -> None:
        """Verify caller is reviewer/admin, not the subject, and not in the NGO."""
        role_count = await conn.fetchval(
            """
            SELECT COUNT(*)::int
            FROM public.user_roles
            WHERE user_id = $1 AND role IN ('reviewer', 'admin')
            """,
            user_id,
        )
        if not role_count:
            raise AppError(
                code="FORBIDDEN",
                message="Independent reviewer or admin role is required.",
                status_code=403,
            )
        if user_id == subject_user_id:
            raise AppError(
                code="FORBIDDEN",
                message="Moderators cannot decide their own case.",
                status_code=403,
            )
        if ngo_id is not None:
            is_ngo_member = await conn.fetchval(
                """
                SELECT EXISTS (
                    SELECT 1 FROM public.ngo_members
                    WHERE ngo_id = $1 AND user_id = $2
                )
                """,
                ngo_id,
                user_id,
            )
            if is_ngo_member:
                raise AppError(
                    code="FORBIDDEN",
                    message="NGO members cannot decide moderation actions for their own NGO.",
                    status_code=403,
                )

    async def decide_no_show_allegation(
        self,
        *,
        allegation_id: UUID,
        reviewer_user_id: UUID,
        decision: str,
        settings: Settings,
    ) -> dict[str, Any]:
        """Independently confirm or reject a no-show allegation."""
        now = datetime.now(timezone.utc)
        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                allegation = await conn.fetchrow(
                    """
                    SELECT id, application_id, project_id, user_id, ngo_id, reason, status
                    FROM public.no_show_allegations
                    WHERE id = $1
                    FOR UPDATE
                    """,
                    allegation_id,
                )
                if allegation is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="No-show allegation not found.",
                        status_code=404,
                    )
                await self._require_independent_moderator(
                    conn,
                    user_id=reviewer_user_id,
                    ngo_id=allegation["ngo_id"],
                    subject_user_id=allegation["user_id"],
                )
                if allegation["status"] != "alleged":
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="No-show allegation has already been decided.",
                        status_code=409,
                    )

                next_status = "confirmed" if decision == "confirm" else "rejected"
                updated = await conn.fetchrow(
                    """
                    UPDATE public.no_show_allegations
                    SET status = $2,
                        reviewed_by = $3,
                        reviewed_at = $4
                    WHERE id = $1
                    RETURNING id, status, reviewed_by, reviewed_at
                    """,
                    allegation_id,
                    next_status,
                    reviewer_user_id,
                    now,
                )

                restriction_data: dict[str, Any] | None = None
                if decision == "confirm":
                    await conn.execute(
                        "UPDATE public.cleanup_applications SET status = 'no_show' WHERE id = $1",
                        allegation["application_id"],
                    )
                    confirmed_count = await conn.fetchval(
                        """
                        SELECT COUNT(*)::int
                        FROM public.no_show_allegations
                        WHERE user_id = $1
                          AND status = 'confirmed'
                          AND created_at >= now() - ($2 * interval '1 month')
                        """,
                        allegation["user_id"],
                        settings.RESTRICTION_ROLLING_MONTHS,
                    )
                    violation_number, restricted_until, manual_review = (
                        compute_progressive_restriction(
                            int(confirmed_count or 1),
                            settings,
                            now,
                        )
                    )
                    restriction_row = await conn.fetchrow(
                        """
                        INSERT INTO public.account_restrictions (
                            user_id, allegation_id, violation_number, reason,
                            restricted_from, restricted_until, manual_review_required, status
                        )
                        VALUES ($1, $2, $3, $4, $5, $6, $7, 'active')
                        RETURNING
                            id, user_id, allegation_id, violation_number, reason,
                            restricted_from, restricted_until, manual_review_required, status
                        """,
                        allegation["user_id"],
                        allegation_id,
                        violation_number,
                        allegation["reason"],
                        now,
                        restricted_until,
                        manual_review,
                    )
                    restriction_data = dict(restriction_row)

        return {
            "allegation_id": updated["id"],
            "status": updated["status"],
            "reviewed_by": updated["reviewed_by"],
            "reviewed_at": updated["reviewed_at"],
            "restriction": restriction_data,
        }

    async def submit_restriction_appeal(
        self,
        *,
        restriction_id: UUID,
        user_id: UUID,
        appeal_reason: str,
    ) -> dict[str, Any]:
        """Allow a restricted user to submit an appeal against their active restriction."""
        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                restriction = await conn.fetchrow(
                    """
                    SELECT id, user_id, allegation_id, status, overturned_at
                    FROM public.account_restrictions
                    WHERE id = $1
                    FOR UPDATE
                    """,
                    restriction_id,
                )
                if restriction is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Account restriction not found.",
                        status_code=404,
                    )
                if restriction["user_id"] != user_id:
                    raise AppError(
                        code="FORBIDDEN",
                        message="Only the restricted account owner may appeal this restriction.",
                        status_code=403,
                    )
                if restriction["status"] != "active" or restriction["overturned_at"] is not None:
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="Only active restrictions can be appealed.",
                        status_code=409,
                    )
                existing = await conn.fetchval(
                    """
                    SELECT id FROM public.restriction_appeals
                    WHERE restriction_id = $1 AND status = 'submitted'
                    LIMIT 1
                    """,
                    restriction_id,
                )
                if existing is not None:
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="An appeal has already been submitted for this restriction.",
                        status_code=409,
                    )
                appeal = await conn.fetchrow(
                    """
                    INSERT INTO public.restriction_appeals (
                        restriction_id, allegation_id, user_id, appeal_reason, status
                    )
                    VALUES ($1, $2, $3, $4, 'submitted')
                    RETURNING
                        id, restriction_id, allegation_id, user_id,
                        appeal_reason, status, created_at
                    """,
                    restriction_id,
                    restriction["allegation_id"],
                    user_id,
                    appeal_reason,
                )
        return dict(appeal)

    async def decide_restriction_appeal(
        self,
        *,
        appeal_id: UUID,
        reviewer_user_id: UUID,
        decision: str,
        reviewer_notes: str | None,
    ) -> dict[str, Any]:
        """Independently approve (overturn) or reject a restriction appeal."""
        now = datetime.now(timezone.utc)
        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                appeal = await conn.fetchrow(
                    """
                    SELECT
                        ra.id, ra.restriction_id, ra.allegation_id, ra.user_id, ra.status,
                        nsa.ngo_id
                    FROM public.restriction_appeals ra
                    LEFT JOIN public.no_show_allegations nsa ON nsa.id = ra.allegation_id
                    WHERE ra.id = $1
                    FOR UPDATE OF ra
                    """,
                    appeal_id,
                )
                if appeal is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Restriction appeal not found.",
                        status_code=404,
                    )
                await self._require_independent_moderator(
                    conn,
                    user_id=reviewer_user_id,
                    ngo_id=appeal["ngo_id"],
                    subject_user_id=appeal["user_id"],
                )
                if appeal["status"] != "submitted":
                    raise AppError(
                        code="REPORT_CONFLICT",
                        message="Appeal has already been decided.",
                        status_code=409,
                    )

                next_status = "approved" if decision == "approve" else "rejected"
                await conn.execute(
                    """
                    UPDATE public.restriction_appeals
                    SET status = $2,
                        reviewed_by = $3,
                        reviewer_notes = $4,
                        reviewed_at = $5
                    WHERE id = $1
                    """,
                    appeal_id,
                    next_status,
                    reviewer_user_id,
                    reviewer_notes,
                    now,
                )

                restriction_status = "active"
                if decision == "approve":
                    restriction_status = "overturned"
                    await conn.execute(
                        """
                        UPDATE public.account_restrictions
                        SET status = 'overturned',
                            overturned_by = $2,
                            overturned_at = $3
                        WHERE id = $1
                        """,
                        appeal["restriction_id"],
                        reviewer_user_id,
                        now,
                    )
                    if appeal["allegation_id"] is not None:
                        await conn.execute(
                            """
                            UPDATE public.no_show_allegations
                            SET status = 'overturned',
                                reviewed_by = $2,
                                reviewed_at = $3
                            WHERE id = $1
                            """,
                            appeal["allegation_id"],
                            reviewer_user_id,
                            now,
                        )

        return {
            "appeal_id": appeal_id,
            "restriction_id": appeal["restriction_id"],
            "status": next_status,
            "restriction_status": restriction_status,
            "reviewed_by": reviewer_user_id,
            "reviewed_at": now,
        }

    async def get_profile_dashboard(self, *, user_id: UUID) -> dict[str, Any] | None:
        """Fetch full profile dashboard (stats, badges, my_reports, ngo_history, restriction)."""
        now = datetime.now(timezone.utc)
        async with self._pool.acquire(timeout=5) as conn:
            profile_row = await conn.fetchrow(
                """
                SELECT user_id, username, display_name, avatar_storage_path, is_deleted, created_at
                FROM public.profiles
                WHERE user_id = $1
                """,
                user_id,
            )
            if profile_row is None:
                return None

            report_rows = await conn.fetch(
                """
                SELECT
                    r.id,
                    r.category,
                    r.status,
                    aa.reportability,
                    extensions.ST_Y(r.location_public::extensions.geometry) AS public_lat,
                    extensions.ST_X(r.location_public::extensions.geometry) AS public_lng,
                    r.observed_at,
                    r.created_at,
                    (
                        SELECT cr.cluster_id
                        FROM public.cluster_reports cr
                        WHERE cr.report_id = r.id
                        ORDER BY cr.cluster_id
                        LIMIT 1
                    ) AS cluster_id
                FROM public.reports r
                LEFT JOIN LATERAL (
                    SELECT reportability
                    FROM public.ai_analyses
                    WHERE report_id = r.id
                    ORDER BY created_at DESC
                    LIMIT 1
                ) aa ON true
                WHERE r.user_id = $1
                ORDER BY r.created_at DESC
                LIMIT 100
                """,
                user_id,
            )
            history_rows = await conn.fetch(
                """
                SELECT
                    ca.project_id,
                    cp.title AS project_title,
                    np.name AS ngo_name,
                    cp.project_status,
                    ca.status AS application_status,
                    ca.participation_type,
                    ca.role_name,
                    cp.scheduled_start,
                    cp.scheduled_end,
                    car.id AS attendance_id,
                    COALESCE(car.verified_hours, 0.0) AS verified_hours,
                    COALESCE(car.training_completed, false) AS training_completed,
                    car.training_code,
                    COALESCE(car.certificate_issued, false) AS certificate_issued,
                    car.compensation_status,
                    COALESCE(car.payout_amount_inr, 0.0) AS payout_amount_inr
                FROM public.cleanup_applications ca
                JOIN public.cleanup_projects cp ON cp.id = ca.project_id
                JOIN public.ngo_partners np ON np.id = cp.ngo_id
                LEFT JOIN public.cleanup_attendance_records car ON car.application_id = ca.id
                WHERE ca.user_id = $1
                ORDER BY cp.scheduled_start DESC
                LIMIT 100
                """,
                user_id,
            )
            earned_badge_rows = await conn.fetch(
                """
                SELECT badge_code, earned_at
                FROM public.user_badges
                WHERE user_id = $1 AND revoked_at IS NULL
                """,
                user_id,
            )
            restriction_row = await conn.fetchrow(
                """
                SELECT
                    ar.id,
                    ar.violation_number,
                    ar.reason,
                    ar.restricted_from,
                    ar.restricted_until,
                    ar.manual_review_required,
                    ar.status,
                    ar.overturned_at,
                    (
                        SELECT ra.status
                        FROM public.restriction_appeals ra
                        WHERE ra.restriction_id = ar.id
                        ORDER BY ra.created_at DESC
                        LIMIT 1
                    ) AS appeal_status
                FROM public.account_restrictions ar
                WHERE ar.user_id = $1
                  AND ar.status = 'active'
                  AND ar.overturned_at IS NULL
                ORDER BY ar.restricted_until DESC
                LIMIT 1
                """,
                user_id,
            )

        reports_list = [dict(r) for r in report_rows]
        history_list = [dict(h) for h in history_rows]
        earned_at_map = {r["badge_code"]: r["earned_at"] for r in earned_badge_rows}

        evaluation = evaluate_user_badges(
            reports_list,
            [h for h in history_list if h.get("attendance_id") is not None],
        )
        badges = [
            {
                **item,
                "earned_at": earned_at_map.get(item["code"]) if item["earned"] else None,
            }
            for item in evaluation.badge_items_with_progress
        ]
        total_hours = sum(float(h.get("verified_hours") or 0.0) for h in history_list)

        my_reports = [
            {
                "id": r["id"],
                "category": r.get("category"),
                "status": r["status"],
                "reportability": r.get("reportability"),
                "public_location": {
                    "latitude": float(r["public_lat"]),
                    "longitude": float(r["public_lng"]),
                },
                "observed_at": r["observed_at"],
                "created_at": r["created_at"],
                "cluster_id": r.get("cluster_id"),
            }
            for r in reports_list
        ]
        ngo_history = [
            {
                "project_id": h["project_id"],
                "project_title": h["project_title"],
                "ngo_name": h["ngo_name"],
                "project_status": h["project_status"],
                "application_status": h["application_status"],
                "participation_type": h["participation_type"],
                "role_name": h["role_name"],
                "verified_hours": float(h["verified_hours"]),
                "training_completed": bool(h["training_completed"]),
                "training_code": h.get("training_code"),
                "certificate_issued": bool(h["certificate_issued"]),
                "compensation_status": h.get("compensation_status"),
                "payout_amount_inr": float(h["payout_amount_inr"]),
                "scheduled_start": h["scheduled_start"],
                "scheduled_end": h["scheduled_end"],
            }
            for h in history_list
        ]

        active_restriction: dict[str, Any] | None = None
        if restriction_row is not None and is_restriction_active(dict(restriction_row), now):
            active_restriction = {
                "id": restriction_row["id"],
                "violation_number": restriction_row["violation_number"],
                "reason": restriction_row["reason"],
                "restricted_from": restriction_row["restricted_from"],
                "restricted_until": restriction_row["restricted_until"],
                "manual_review_required": bool(restriction_row["manual_review_required"]),
                "status": restriction_row["status"],
                "appeal_status": restriction_row["appeal_status"],
            }

        return {
            "profile": dict(profile_row),
            "stats": {
                "verified_reports_count": evaluation.verified_reports_count,
                "completed_cleanups_count": evaluation.completed_cleanups_count,
                "total_verified_hours": total_hours,
                "earned_badges_count": len(evaluation.earned_codes),
            },
            "badges": badges,
            "my_reports": my_reports,
            "ngo_history": ngo_history,
            "active_restriction": active_restriction,
        }

    async def update_profile_avatar(
        self,
        *,
        user_id: UUID,
        avatar_storage_path: str | None,
    ) -> dict[str, Any]:
        """Set or clear profiles.avatar_storage_path and return previous path."""
        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                existing = await conn.fetchrow(
                    """
                    SELECT user_id, avatar_storage_path
                    FROM public.profiles
                    WHERE user_id = $1
                    FOR UPDATE
                    """,
                    user_id,
                )
                if existing is None:
                    raise AppError(
                        code="RESOURCE_NOT_FOUND",
                        message="Profile not found.",
                        status_code=404,
                    )
                previous_path = existing["avatar_storage_path"]
                await conn.execute(
                    """
                    UPDATE public.profiles
                    SET avatar_storage_path = $2
                    WHERE user_id = $1
                    """,
                    user_id,
                    avatar_storage_path,
                )
        return {"previous_avatar_storage_path": previous_path}

    async def get_deletion_audit(self, *, user_id: UUID) -> dict[str, Any] | None:
        """Fetch existing account deletion audit record for idempotent retries."""
        query = """
            SELECT user_id, anonymized_username, auth_deleted, avatar_deleted, deleted_at
            FROM public.account_deletion_audit
            WHERE user_id = $1
        """
        async with self._pool.acquire(timeout=5) as conn:
            row = await conn.fetchrow(query, user_id)
        return dict(row) if row is not None else None

    async def finalize_account_deletion(
        self,
        *,
        user_id: UUID,
        avatar_deleted: bool,
    ) -> dict[str, Any]:
        """Cancel upcoming cleanups, clear personal notifications, anonymize profile, and audit."""
        anonymized_username = f"deleted_user_{str(user_id).replace('-', '')[:12]}"
        async with self._pool.acquire(timeout=5) as conn:
            async with conn.transaction():
                await conn.execute(
                    """
                    UPDATE public.cleanup_applications ca
                    SET status = 'cancelled',
                        cancelled_at = COALESCE(ca.cancelled_at, now())
                    FROM public.cleanup_projects cp
                    WHERE ca.project_id = cp.id
                      AND ca.user_id = $1
                      AND ca.status IN ('applied', 'accepted', 'confirmed', 'selected')
                      AND cp.project_status NOT IN ('completed', 'cancelled')
                    """,
                    user_id,
                )
                await conn.execute(
                    "DELETE FROM public.notifications WHERE user_id = $1",
                    user_id,
                )
                await conn.execute(
                    "DELETE FROM public.user_alert_preferences WHERE user_id = $1",
                    user_id,
                )
                await conn.execute(
                    """
                    INSERT INTO public.profiles (
                        user_id, username, display_name, avatar_storage_path, is_deleted, deleted_at
                    )
                    VALUES ($1, $2, 'Deleted User', NULL, true, now())
                    ON CONFLICT (user_id) DO UPDATE
                    SET username = EXCLUDED.username,
                        display_name = 'Deleted User',
                        avatar_storage_path = NULL,
                        is_deleted = true,
                        deleted_at = COALESCE(public.profiles.deleted_at, now())
                    """,
                    user_id,
                    anonymized_username,
                )
                audit_row = await conn.fetchrow(
                    """
                    INSERT INTO public.account_deletion_audit (
                        user_id, anonymized_username, auth_deleted, avatar_deleted
                    )
                    VALUES ($1, $2, true, $3)
                    ON CONFLICT (user_id) DO UPDATE
                    SET auth_deleted = true,
                        avatar_deleted = public.account_deletion_audit.avatar_deleted OR EXCLUDED.avatar_deleted
                    RETURNING user_id, anonymized_username, auth_deleted, avatar_deleted, deleted_at
                    """,
                    user_id,
                    anonymized_username,
                    avatar_deleted,
                )
        return dict(audit_row)
