"""Deterministic spatial-temporal clustering for hazard reports."""

from collections import Counter
from dataclasses import dataclass
from datetime import datetime
from typing import Literal
from uuid import UUID

from app.core.config import Settings
from app.services.geo_privacy import generalize_coordinates, haversine_distance_metres

RELATED_CATEGORY_PAIRS: frozenset[frozenset[str]] = frozenset(
    {frozenset({"stagnant_water", "open_sewage"})}
)


@dataclass(frozen=True)
class ReportPoint:
    """Normalized report input for deterministic clustering and risk evaluation."""

    report_id: UUID
    user_id: UUID
    idempotency_key: str
    category: str
    latitude_exact: float
    longitude_exact: float
    observed_at: datetime
    created_at: datetime


@dataclass(frozen=True)
class ClusterResult:
    """Deterministic output describing a candidate or active incident cluster."""

    status: Literal["candidate", "active"]
    primary_category: str
    center_public: tuple[float, float]
    extent_radius_m: int
    report_count: int
    distinct_user_count: int
    report_ids: list[UUID]
    relationship_reasons: dict[UUID, str]
    started_at: datetime
    last_observed_at: datetime
    cluster_id: UUID | None = None


def are_categories_related(category_a: str, category_b: str) -> bool:
    """Return True if two hazard categories may group into the same cluster."""
    if category_a == "other_uncertain" or category_b == "other_uncertain":
        return category_a == category_b
    if category_a == category_b:
        return True
    return frozenset({category_a, category_b}) in RELATED_CATEGORY_PAIRS


def _deduplicate_reports(reports: list[ReportPoint]) -> list[ReportPoint]:
    """Sort deterministically and remove duplicate report IDs or idempotency keys."""
    ordered = sorted(
        reports,
        key=lambda r: (r.observed_at, r.created_at, str(r.report_id)),
    )
    seen_ids: set[UUID] = set()
    seen_keys: set[tuple[UUID, str]] = set()
    deduped: list[ReportPoint] = []
    for report in ordered:
        idem_pair = (report.user_id, report.idempotency_key)
        if report.report_id in seen_ids or idem_pair in seen_keys:
            continue
        seen_ids.add(report.report_id)
        seen_keys.add(idem_pair)
        deduped.append(report)
    return deduped


def _primary_category(members: list[ReportPoint], anchor_category: str) -> str:
    """Select the dominant category deterministically."""
    counts = Counter(m.category for m in members)
    return min(
        counts.keys(),
        key=lambda cat: (-counts[cat], 0 if cat == anchor_category else 1, cat),
    )


def _build_cluster_result(
    members: list[ReportPoint],
    reasons: dict[UUID, str],
    settings: Settings,
) -> ClusterResult:
    """Summarize a group of clustered reports into a ClusterResult."""
    anchor = members[0]
    mean_lat = sum(m.latitude_exact for m in members) / len(members)
    mean_lng = sum(m.longitude_exact for m in members) / len(members)
    center_public = generalize_coordinates(
        mean_lat,
        mean_lng,
        settings.PUBLIC_LOCATION_GRID_METRES,
    )
    extent_radius_m = int(
        round(
            max(
                haversine_distance_metres(
                    mean_lat,
                    mean_lng,
                    m.latitude_exact,
                    m.longitude_exact,
                )
                for m in members
            )
        )
    )
    distinct_users = len({m.user_id for m in members})
    is_active = (
        len(members) >= settings.HOTSPOT_MIN_REPORTS
        and distinct_users >= settings.HOTSPOT_MIN_DISTINCT_USERS
    )
    return ClusterResult(
        status="active" if is_active else "candidate",
        primary_category=_primary_category(members, anchor.category),
        center_public=center_public,
        extent_radius_m=extent_radius_m,
        report_count=len(members),
        distinct_user_count=distinct_users,
        report_ids=[m.report_id for m in members],
        relationship_reasons=reasons,
        started_at=min(m.observed_at for m in members),
        last_observed_at=max(m.observed_at for m in members),
    )


def cluster_reports(
    reports: list[ReportPoint],
    settings: Settings,
) -> list[ClusterResult]:
    """Group reports into non-chaining spatial-temporal clusters."""
    deduped = _deduplicate_reports(reports)
    window_seconds = settings.CLUSTER_WINDOW_HOURS * 3600
    groups: list[tuple[list[ReportPoint], dict[UUID, str]]] = []

    for report in deduped:
        best_index: int | None = None
        best_distance: float | None = None

        for idx, (members, _) in enumerate(groups):
            anchor = members[0]
            if not are_categories_related(anchor.category, report.category):
                continue
            elapsed = (report.observed_at - anchor.observed_at).total_seconds()
            if elapsed > window_seconds:
                continue
            distance = haversine_distance_metres(
                anchor.latitude_exact,
                anchor.longitude_exact,
                report.latitude_exact,
                report.longitude_exact,
            )
            if distance > settings.CLUSTER_RADIUS_METRES:
                continue
            if best_distance is None or distance < best_distance:
                best_index = idx
                best_distance = distance

        if best_index is None:
            groups.append(([report], {report.report_id: "anchor_report"}))
        else:
            members, reasons = groups[best_index]
            anchor = members[0]
            reason = (
                "same_category_within_radius"
                if report.category == anchor.category
                else "related_category_within_radius"
            )
            members.append(report)
            reasons[report.report_id] = reason

    return [
        _build_cluster_result(members, reasons, settings)
        for members, reasons in groups
    ]
