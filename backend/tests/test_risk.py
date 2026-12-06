"""Unit tests for deterministic risk assessment rules and guardrails."""

from datetime import datetime, timedelta, timezone
from uuid import uuid4

import pytest

from app.core.config import Settings
from app.services.clustering_service import ClusterResult, ReportPoint, cluster_reports
from app.services.risk_service import (
    RULE_VERSION,
    _validate_non_diagnostic_text,
    assess_cluster_risk,
)

BASE_TIME = datetime(2026, 1, 1, 12, 0, tzinfo=timezone.utc)


def _report(category: str, user_id=None, offset_h: float = 0.0) -> ReportPoint:
    rid = uuid4()
    return ReportPoint(
        report_id=rid,
        user_id=user_id or uuid4(),
        idempotency_key=f"k-{rid}",
        category=category,
        latitude_exact=10.0,
        longitude_exact=20.0,
        observed_at=BASE_TIME + timedelta(hours=offset_h),
        created_at=BASE_TIME + timedelta(hours=offset_h, minutes=1),
    )


def test_insufficient_evidence_for_candidate_or_single_user_or_all_uncertain() -> None:
    settings = Settings()
    same_user = uuid4()

    # 3 reports from 1 user -> candidate -> insufficient_evidence (never low)
    r_single_user = [_report("open_sewage", user_id=same_user, offset_h=i) for i in range(3)]
    c_candidate = cluster_reports(r_single_user, settings)[0]
    a_candidate = assess_cluster_risk(c_candidate, r_single_user, settings)
    assert a_candidate.priority == "insufficient_evidence"
    assert a_candidate.rule_version == RULE_VERSION

    # 3 reports from 3 users, all other_uncertain -> insufficient_evidence
    r_uncertain = [_report("other_uncertain", offset_h=i) for i in range(3)]
    c_uncertain = cluster_reports(r_uncertain, settings)[0]
    assert c_uncertain.status == "active"
    a_uncertain = assess_cluster_risk(c_uncertain, r_uncertain, settings)
    assert a_uncertain.priority == "insufficient_evidence"


def test_deterministic_low_moderate_and_high_priorities() -> None:
    settings = Settings()
    u1, u2, u3 = uuid4(), uuid4(), uuid4()

    # Low: garbage_accumulation (weight 1) + 2 distinct users (bonus 0) -> score 1
    r_low = [
        _report("garbage_accumulation", user_id=u1, offset_h=0),
        _report("garbage_accumulation", user_id=u1, offset_h=1),
        _report("garbage_accumulation", user_id=u2, offset_h=2),
    ]
    c_low = cluster_reports(r_low, settings)[0]
    a_low = assess_cluster_risk(c_low, r_low, settings)
    assert a_low.priority == "low"

    # Moderate: open_sewage (weight 3) + 2 distinct users (bonus 0) -> score 3
    r_mod = [
        _report("open_sewage", user_id=u1, offset_h=0),
        _report("open_sewage", user_id=u1, offset_h=1),
        _report("open_sewage", user_id=u2, offset_h=2),
    ]
    c_mod = cluster_reports(r_mod, settings)[0]
    a_mod = assess_cluster_risk(c_mod, r_mod, settings)
    assert a_mod.priority == "moderate"

    # High: open_sewage + stagnant_water (weight 3 + co-occurring 1 + 3 users 1 = 5)
    r_high = [
        _report("open_sewage", user_id=u1, offset_h=0),
        _report("stagnant_water", user_id=u2, offset_h=1),
        _report("open_sewage", user_id=u3, offset_h=2),
    ]
    c_high = cluster_reports(r_high, settings)[0]
    a_high = assess_cluster_risk(c_high, r_high, settings)
    assert a_high.priority == "high"
    assert a_high.evidence_json["report_ids"] == sorted(str(r.report_id) for r in r_high)
    assert a_high.evidence_json["co_occurring_related_hazards"] is True
    assert len(a_high.limitations) >= 1


@pytest.mark.parametrize(
    "forbidden",
    ["confirmed disease", "Outbreak detected", "pathogen confirmed in water"],
)
def test_forbidden_diagnostic_terms_rejected(forbidden: str) -> None:
    with pytest.raises(ValueError):
        _validate_non_diagnostic_text(forbidden)


def test_mismatched_cluster_count_enforces_insufficient_evidence() -> None:
    settings = Settings()
    cluster = ClusterResult(
        status="active",
        primary_category="open_sewage",
        center_public=(10.0, 20.0),
        extent_radius_m=10,
        report_count=2,
        distinct_user_count=2,
        report_ids=[],
        relationship_reasons={},
        started_at=BASE_TIME,
        last_observed_at=BASE_TIME,
    )
    assessment = assess_cluster_risk(cluster, [], settings)
    assert assessment.priority == "insufficient_evidence"
