"""Unit tests for alert candidate evaluation, opt-in, radius, and suppression."""

from datetime import datetime, timedelta, timezone
from uuid import uuid4

from app.core.config import Settings
from app.services.alert_service import (
    NotificationPreference,
    RecentAlert,
    evaluate_alert_candidates,
)
from app.services.clustering_service import ClusterResult
from app.services.risk_service import RiskAssessmentResult

NOW = datetime(2026, 1, 2, 12, 0, tzinfo=timezone.utc)


def _cluster(*, status: str = "active", category: str = "open_sewage") -> ClusterResult:
    return ClusterResult(
        status=status,  # type: ignore[arg-type]
        primary_category=category,
        center_public=(10.0, 20.0),
        extent_radius_m=25,
        report_count=3,
        distinct_user_count=2,
        report_ids=[uuid4(), uuid4(), uuid4()],
        relationship_reasons={},
        started_at=NOW - timedelta(hours=2),
        last_observed_at=NOW - timedelta(minutes=10),
        cluster_id=uuid4(),
    )


def _assessment(priority: str = "moderate") -> RiskAssessmentResult:
    return RiskAssessmentResult(
        priority=priority,  # type: ignore[arg-type]
        rationale="Environmental conditions observed.",
        evidence_json={},
        limitations=["Informational only."],
    )


def test_skips_inactive_or_insufficient_evidence_clusters() -> None:
    settings = Settings()
    pref = NotificationPreference(
        user_id=uuid4(),
        alerts_enabled=True,
        home_latitude=10.0,
        home_longitude=20.0,
        radius_m=1000,
        categories=[],
    )
    assert (
        evaluate_alert_candidates(
            _cluster(status="candidate"),
            _assessment("moderate"),
            [pref],
            [],
            settings,
            NOW,
        )
        == []
    )
    assert (
        evaluate_alert_candidates(
            _cluster(status="active"),
            _assessment("insufficient_evidence"),
            [pref],
            [],
            settings,
            NOW,
        )
        == []
    )


def test_filters_opt_out_missing_home_location_radius_and_categories() -> None:
    settings = Settings()
    cluster = _cluster(category="open_sewage")
    assessment = _assessment("moderate")

    opt_out = NotificationPreference(uuid4(), False, 10.0, 20.0, 2000, [])
    no_lat = NotificationPreference(uuid4(), True, None, 20.0, 2000, [])
    no_lng = NotificationPreference(uuid4(), True, 10.0, None, 2000, [])
    too_far = NotificationPreference(uuid4(), True, 11.0, 20.0, 2000, [])
    wrong_cat = NotificationPreference(uuid4(), True, 10.0, 20.0, 2000, ["garbage_accumulation"])
    eligible_all_cats = NotificationPreference(uuid4(), True, 10.001, 20.001, 2000, [])

    results = evaluate_alert_candidates(
        cluster,
        assessment,
        [opt_out, no_lat, no_lng, too_far, wrong_cat, eligible_all_cats],
        [],
        settings,
        NOW,
    )
    assert len(results) == 1
    assert results[0].user_id == eligible_all_cats.user_id
    assert "Potential environmental concern" in results[0].title
    assert "outbreak" not in results[0].body.lower()


def test_suppression_within_window_and_allowance_after_expiry() -> None:
    settings = Settings()
    cluster = _cluster()
    assessment = _assessment("high")
    user_id = uuid4()
    pref = NotificationPreference(user_id, True, 10.0, 20.0, 1000, [])

    recent_within = [RecentAlert(user_id=user_id, cluster_id=cluster.cluster_id, sent_at=NOW - timedelta(hours=23))]
    assert evaluate_alert_candidates(cluster, assessment, [pref], recent_within, settings, NOW) == []

    recent_expired = [RecentAlert(user_id=user_id, cluster_id=cluster.cluster_id, sent_at=NOW - timedelta(hours=25))]
    allowed = evaluate_alert_candidates(cluster, assessment, [pref], recent_expired, settings, NOW)
    assert len(allowed) == 1
    assert allowed[0].user_id == user_id
