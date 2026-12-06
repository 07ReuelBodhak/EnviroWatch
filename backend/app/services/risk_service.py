"""Deterministic environmental risk assessment for incident clusters."""

from dataclasses import dataclass
from typing import Any, Literal

from app.core.config import Settings
from app.services.clustering_service import ClusterResult, ReportPoint

RULE_VERSION = "1.0"

RiskPriority = Literal["low", "moderate", "high", "insufficient_evidence"]

CATEGORY_WEIGHTS: dict[str, int] = {
    "dead_animal": 3,
    "open_sewage": 3,
    "open_waste_burning": 3,
    "stagnant_water": 2,
    "garbage_accumulation": 1,
    "other_uncertain": 0,
}

FORBIDDEN_DIAGNOSTIC_TERMS: tuple[str, ...] = (
    "confirmed disease",
    "outbreak",
    "pathogen confirmed",
)

NON_DIAGNOSTIC_LIMITATIONS: tuple[str, ...] = (
    "Priority reflects community-reported environmental conditions only and is not a medical diagnosis or laboratory finding.",
    "No pathogen or disease presence is confirmed by automated visual or spatial clustering.",
)


@dataclass(frozen=True)
class RiskAssessmentResult:
    """Deterministic risk assessment output for a cluster."""

    priority: RiskPriority
    rationale: str
    evidence_json: dict[str, Any]
    limitations: list[str]
    rule_version: str = RULE_VERSION


def _validate_non_diagnostic_text(text: str) -> None:
    """Reject text containing forbidden diagnostic or outbreak claims."""
    lowered = text.lower()
    for term in FORBIDDEN_DIAGNOSTIC_TERMS:
        if term in lowered:
            raise ValueError(f"forbidden diagnostic term detected: {term}")


def _validate_assessment_copy(rationale: str, limitations: list[str]) -> None:
    """Validate all generated rationale and limitation strings."""
    _validate_non_diagnostic_text(rationale)
    for item in limitations:
        _validate_non_diagnostic_text(item)


def assess_cluster_risk(
    cluster: ClusterResult,
    reports: list[ReportPoint],
    settings: Settings,
) -> RiskAssessmentResult:
    """Compute deterministic environmental risk priority for a cluster."""
    cluster_id_set = set(cluster.report_ids)
    cluster_reports = [r for r in reports if r.report_id in cluster_id_set]
    sorted_report_ids = [str(rid) for rid in sorted(cluster.report_ids, key=str)]
    distinct_categories = sorted(
        {r.category for r in cluster_reports if r.category != "other_uncertain"}
    )
    all_uncertain = not cluster_reports or all(
        r.category == "other_uncertain" for r in cluster_reports
    )
    co_occurring = len(distinct_categories) > 1
    limitations = list(NON_DIAGNOSTIC_LIMITATIONS)

    insufficient = (
        cluster.status != "active"
        or cluster.report_count < settings.HOTSPOT_MIN_REPORTS
        or cluster.distinct_user_count < settings.HOTSPOT_MIN_DISTINCT_USERS
        or all_uncertain
    )

    if insufficient:
        priority: RiskPriority = "insufficient_evidence"
        rationale = (
            "Insufficient corroborating evidence to assign an environmental risk priority: "
            f"status={cluster.status}, reports={cluster.report_count}, "
            f"distinct_users={cluster.distinct_user_count}."
        )
    else:
        base_weight = max(
            (CATEGORY_WEIGHTS.get(r.category, 0) for r in cluster_reports),
            default=0,
        )
        user_bonus = (
            2 if cluster.distinct_user_count >= 5 else 1 if cluster.distinct_user_count >= 3 else 0
        )
        co_occurrence_bonus = 1 if co_occurring else 0
        score = base_weight + user_bonus + co_occurrence_bonus

        if score >= 5:
            priority = "high"
        elif score >= 3:
            priority = "moderate"
        else:
            priority = "low"

        rationale = (
            f"Assigned {priority} environmental risk priority based on {cluster.report_count} "
            f"reports from {cluster.distinct_user_count} distinct contributors for "
            f"{cluster.primary_category} (score={score})."
        )

    evidence_json: dict[str, Any] = {
        "report_ids": sorted_report_ids,
        "categories": sorted({r.category for r in cluster_reports}),
        "report_count": cluster.report_count,
        "distinct_user_count": cluster.distinct_user_count,
        "co_occurring_related_hazards": co_occurring,
    }
    _validate_assessment_copy(rationale, limitations)
    return RiskAssessmentResult(
        priority=priority,
        rationale=rationale,
        evidence_json=evidence_json,
        limitations=limitations,
        rule_version=RULE_VERSION,
    )
