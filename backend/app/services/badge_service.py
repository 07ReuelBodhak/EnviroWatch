"""Deterministic non-monetary badge catalog and evaluation service."""

from collections.abc import Iterable, Mapping
from dataclasses import dataclass
from typing import Any, Literal

BadgeCategory = Literal["reporting", "cleanup", "training"]

REPORTING_QUALIFYING_STATUSES = frozenset({"verified", "cleanup_in_progress", "resolved"})


@dataclass(frozen=True, slots=True)
class BadgeDefinition:
    """Immutable definition for a non-monetary EnviroWatch badge."""

    code: str
    category: BadgeCategory
    title: str
    description: str
    milestone_count: int


BADGE_CATALOG: tuple[BadgeDefinition, ...] = (
    BadgeDefinition(
        code="first_observer",
        category="reporting",
        title="First Observer",
        description="Submitted your first verified environmental hazard report.",
        milestone_count=1,
    ),
    BadgeDefinition(
        code="community_watcher",
        category="reporting",
        title="Community Watcher",
        description="Submitted 5 verified environmental hazard reports.",
        milestone_count=5,
    ),
    BadgeDefinition(
        code="environmental_sentinel",
        category="reporting",
        title="Environmental Sentinel",
        description="Submitted 10 verified environmental hazard reports.",
        milestone_count=10,
    ),
    BadgeDefinition(
        code="neighbourhood_guardian",
        category="reporting",
        title="Neighbourhood Guardian",
        description="Submitted 25 verified environmental hazard reports.",
        milestone_count=25,
    ),
    BadgeDefinition(
        code="eco_advocate",
        category="reporting",
        title="Eco Advocate",
        description="Submitted 50 verified environmental hazard reports.",
        milestone_count=50,
    ),
    BadgeDefinition(
        code="eco_champion",
        category="reporting",
        title="Eco Champion",
        description="Submitted 100 verified environmental hazard reports.",
        milestone_count=100,
    ),
    BadgeDefinition(
        code="first_responder",
        category="cleanup",
        title="First Responder",
        description="Completed your first verified community cleanup.",
        milestone_count=1,
    ),
    BadgeDefinition(
        code="community_helper",
        category="cleanup",
        title="Community Helper",
        description="Completed 5 verified community cleanups.",
        milestone_count=5,
    ),
    BadgeDefinition(
        code="cleanup_champion",
        category="cleanup",
        title="Cleanup Champion",
        description="Completed 10 verified community cleanups.",
        milestone_count=10,
    ),
    BadgeDefinition(
        code="eco_leader",
        category="cleanup",
        title="Eco Leader",
        description="Completed 25 verified community cleanups.",
        milestone_count=25,
    ),
    BadgeDefinition(
        code="environmental_safety_trained",
        category="training",
        title="Environmental Safety Trained",
        description="Completed environmental safety training for cleanup participation.",
        milestone_count=1,
    ),
    BadgeDefinition(
        code="waste_segregation_learner",
        category="training",
        title="Waste Segregation Learner",
        description="Completed waste segregation training for cleanup participation.",
        milestone_count=1,
    ),
    BadgeDefinition(
        code="community_cleanup_contributor",
        category="training",
        title="Community Cleanup Contributor",
        description="Completed community cleanup orientation and safety training.",
        milestone_count=1,
    ),
)

BADGE_BY_CODE: dict[str, BadgeDefinition] = {b.code: b for b in BADGE_CATALOG}


@dataclass(frozen=True, slots=True)
class BadgeEvaluationResult:
    """Deterministic badge evaluation output for a user."""

    earned_codes: list[str]
    revoked_codes: list[str]
    badge_items_with_progress: list[dict[str, Any]]
    verified_reports_count: int
    completed_cleanups_count: int


def _count_qualifying_incidents(verified_reports: Iterable[Mapping[str, Any]]) -> int:
    """Count unique verified incidents excluding duplicates and non-reportable/rejected items."""
    incident_keys: set[str] = set()
    for report in verified_reports:
        status = str(report.get("status") or "").strip().lower()
        reportability = report.get("reportability")
        if status not in REPORTING_QUALIFYING_STATUSES:
            continue
        if reportability == "not_reportable":
            continue
        if report.get("is_duplicate") is True:
            continue

        incident_id = report.get("cluster_id") or report.get("report_id") or report.get("id")
        if incident_id is None:
            continue
        incident_keys.add(str(incident_id))
    return len(incident_keys)


def _count_completed_cleanups(attendance_records: Iterable[Mapping[str, Any]]) -> int:
    """Count completed cleanups with verified_hours > 0 (paid or volunteer_unpaid)."""
    project_keys: set[str] = set()
    for record in attendance_records:
        if str(record.get("project_status") or "").strip().lower() != "completed":
            continue
        verified_hours = float(record.get("verified_hours") or 0.0)
        if verified_hours <= 0.0:
            continue
        key = record.get("project_id") or record.get("application_id") or record.get("id")
        if key is None:
            continue
        project_keys.add(str(key))
    return len(project_keys)


def _completed_training_codes(attendance_records: Iterable[Mapping[str, Any]]) -> set[str]:
    """Collect verified training badge codes from attendance records."""
    codes: set[str] = set()
    for record in attendance_records:
        if record.get("training_completed") is not True:
            continue
        code = record.get("training_code")
        if isinstance(code, str) and code.strip():
            codes.add(code.strip())
    return codes


def evaluate_user_badges(
    verified_reports: Iterable[Mapping[str, Any]],
    attendance_records: Iterable[Mapping[str, Any]],
) -> BadgeEvaluationResult:
    """Evaluate all 13 non-monetary badges and progress from verified DB evidence."""
    reports_list = list(verified_reports)
    attendance_list = list(attendance_records)

    verified_reports_count = _count_qualifying_incidents(reports_list)
    completed_cleanups_count = _count_completed_cleanups(attendance_list)
    training_codes = _completed_training_codes(attendance_list)

    earned_codes: list[str] = []
    revoked_codes: list[str] = []
    items: list[dict[str, Any]] = []

    for badge in BADGE_CATALOG:
        if badge.category == "reporting":
            progress = min(verified_reports_count, badge.milestone_count)
            earned = verified_reports_count >= badge.milestone_count
        elif badge.category == "cleanup":
            progress = min(completed_cleanups_count, badge.milestone_count)
            earned = completed_cleanups_count >= badge.milestone_count
        else:
            earned = badge.code in training_codes
            progress = 1 if earned else 0

        if earned:
            earned_codes.append(badge.code)
        else:
            revoked_codes.append(badge.code)

        items.append(
            {
                "code": badge.code,
                "category": badge.category,
                "title": badge.title,
                "description": badge.description,
                "milestone_count": badge.milestone_count,
                "progress": progress,
                "earned": earned,
            }
        )

    return BadgeEvaluationResult(
        earned_codes=earned_codes,
        revoked_codes=revoked_codes,
        badge_items_with_progress=items,
        verified_reports_count=verified_reports_count,
        completed_cleanups_count=completed_cleanups_count,
    )
