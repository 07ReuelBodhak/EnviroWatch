"""In-app alert candidate evaluation with opt-in, radius, and suppression rules."""

from dataclasses import dataclass
from datetime import datetime, timedelta
from uuid import UUID

from app.core.config import Settings
from app.services.clustering_service import ClusterResult
from app.services.geo_privacy import haversine_distance_metres
from app.services.risk_service import RiskAssessmentResult, _validate_non_diagnostic_text


@dataclass(frozen=True)
class NotificationPreference:
    """User opt-in preferences for proximity-based in-app alerts."""

    user_id: UUID
    alerts_enabled: bool
    home_latitude: float | None
    home_longitude: float | None
    radius_m: int
    categories: list[str]


@dataclass(frozen=True)
class RecentAlert:
    """Prior in-app notification record used for duplicate suppression."""

    user_id: UUID
    cluster_id: UUID
    sent_at: datetime


@dataclass(frozen=True)
class AlertCandidate:
    """Eligible in-app alert ready to persist for an opted-in user."""

    user_id: UUID
    cluster_id: UUID | None
    title: str
    body: str
    distance_m: float


def _is_suppressed(
    user_id: UUID,
    cluster_id: UUID | None,
    recent_alerts: list[RecentAlert],
    suppression_window: timedelta,
    now: datetime,
) -> bool:
    """Return True if a prior alert for (user_id, cluster_id) is still within window."""
    if cluster_id is None:
        return False
    for alert in recent_alerts:
        if alert.user_id != user_id or alert.cluster_id != cluster_id:
            continue
        elapsed = now - alert.sent_at
        if timedelta(0) <= elapsed < suppression_window:
            return True
    return False


def evaluate_alert_candidates(
    cluster: ClusterResult,
    assessment: RiskAssessmentResult,
    preferences_list: list[NotificationPreference],
    recent_alerts: list[RecentAlert],
    settings: Settings,
    now: datetime,
    cluster_id: UUID | None = None,
) -> list[AlertCandidate]:
    """Return eligible in-app alert candidates for an active, assessed cluster."""
    if cluster.status != "active" or assessment.priority == "insufficient_evidence":
        return []

    resolved_cluster_id = cluster_id if cluster_id is not None else cluster.cluster_id
    suppression_window = timedelta(hours=settings.ALERT_SUPPRESSION_HOURS)
    category_label = cluster.primary_category.replace("_", " ")
    title = f"Potential environmental concern nearby ({category_label})"
    body = (
        f"Potential environmental concern reported near your area ({assessment.priority} "
        f"priority, {cluster.report_count} community reports). Informational alert only; "
        "not a confirmed health or medical finding."
    )
    _validate_non_diagnostic_text(title)
    _validate_non_diagnostic_text(body)

    candidates: list[AlertCandidate] = []
    for pref in preferences_list:
        if not pref.alerts_enabled:
            continue
        if pref.home_latitude is None or pref.home_longitude is None or pref.radius_m <= 0:
            continue
        if pref.categories and cluster.primary_category not in pref.categories:
            continue

        distance_m = haversine_distance_metres(
            pref.home_latitude,
            pref.home_longitude,
            cluster.center_public[0],
            cluster.center_public[1],
        )
        if distance_m > pref.radius_m:
            continue
        if _is_suppressed(
            pref.user_id,
            resolved_cluster_id,
            recent_alerts,
            suppression_window,
            now,
        ):
            continue

        candidates.append(
            AlertCandidate(
                user_id=pref.user_id,
                cluster_id=resolved_cluster_id,
                title=title,
                body=body,
                distance_m=distance_m,
            )
        )

    return candidates
