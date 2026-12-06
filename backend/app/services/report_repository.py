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
from app.services.clustering_service import ClusterResult, ReportPoint, cluster_reports
from app.services.geo_privacy import generalize_coordinates
from app.services.risk_service import RULE_VERSION, assess_cluster_risk

PROFILE_REQUIRED_MESSAGE = "Profile setup required before submitting reports or alert preferences"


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
            SELECT user_id, username, display_name, created_at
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
                        if existing["status"] == "submitted":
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
                            location_accuracy_m, observed_at
                        )
                        VALUES (
                            $1, $2, $3, $4, $5,
                            extensions.ST_SetSRID(extensions.ST_MakePoint($6, $7), 4326)::extensions.geography,
                            extensions.ST_SetSRID(extensions.ST_MakePoint($8, $9), 4326)::extensions.geography,
                            $10, $11, $12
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
                    await conn.execute(
                        """
                        INSERT INTO public.ai_analyses (
                            report_id, model_id, prompt_version, schema_version,
                            classification_status, result_json
                        )
                        VALUES ($1, $2, $3, '1', $4, $5::jsonb)
                        """,
                        report_id,
                        model_id,
                        prompt_version,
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
                extensions.ST_Y(r.location_exact::extensions.geometry) AS exact_lat,
                extensions.ST_X(r.location_exact::extensions.geometry) AS exact_lng,
                extensions.ST_Y(r.location_public::extensions.geometry) AS public_lat,
                extensions.ST_X(r.location_public::extensions.geometry) AS public_lng,
                m.storage_path,
                a.classification_status,
                a.result_json
            FROM public.reports r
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
                if idem_row is not None and idem_row["status"] == "submitted":
                    if idem_row["id"] != report_id:
                        raise AppError(
                            code="REPORT_CONFLICT",
                            message="Idempotency key already used for a different report.",
                            status_code=409,
                        )
                    return self._format_finalized(idem_row), True

                target = await conn.fetchrow(
                    """
                    SELECT id, user_id, idempotency_key, status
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
                if target["status"] == "submitted":
                    if target["idempotency_key"] == idempotency_key:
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

                await conn.execute("SELECT pg_catalog.pg_advisory_xact_lock($1)", lock_key)

                updated = await conn.fetchrow(
                    """
                    UPDATE public.reports
                    SET idempotency_key = $2,
                        category = $3,
                        user_description = $4,
                        status = 'submitted',
                        location_exact = extensions.ST_SetSRID(extensions.ST_MakePoint($5, $6), 4326)::extensions.geography,
                        location_public = extensions.ST_SetSRID(extensions.ST_MakePoint($7, $8), 4326)::extensions.geography,
                        location_source = $9,
                        location_accuracy_m = $10,
                        observed_at = $11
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
                    VALUES ($1, $2, 'submitted', $3)
                    """,
                    report_id,
                    target["status"],
                    user_id,
                )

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
            WHERE status = 'submitted'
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
            WHERE status = 'submitted'
              AND extensions.ST_Intersects(
                  location_public::extensions.geometry,
                  extensions.ST_MakeEnvelope($1, $2, $3, $4, 4326)
              )
            ORDER BY observed_at DESC
            LIMIT $5
        """
        async with self._pool.acquire(timeout=5) as conn:
            rows = await conn.fetch(query, min_lng, min_lat, max_lng, max_lat, limit)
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
                ra.priority,
                ra.evidence_json,
                extensions.ST_Y(ic.center_public::extensions.geometry) AS public_lat,
                extensions.ST_X(ic.center_public::extensions.geometry) AS public_lng
            FROM public.incident_clusters ic
            JOIN public.risk_assessments ra
              ON ra.cluster_id = ic.id AND ra.is_current = true
            WHERE ic.status = 'active'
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
            WHERE status = 'submitted'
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
                extensions.ST_Y(ic.center_public::extensions.geometry) AS public_lat,
                extensions.ST_X(ic.center_public::extensions.geometry) AS public_lng,
                ra.priority,
                ra.rationale,
                ra.limitations
            FROM public.incident_clusters ic
            JOIN public.risk_assessments ra
              ON ra.cluster_id = ic.id AND ra.is_current = true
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
