"""Progressive temporary account restriction rules (no permanent auto-ban)."""

from collections.abc import Mapping
from datetime import datetime, timedelta, timezone
from typing import Any

from app.core.config import Settings
from app.core.errors import AppError


def _ensure_utc(dt: datetime) -> datetime:
    if dt.tzinfo is None:
        return dt.replace(tzinfo=timezone.utc)
    return dt.astimezone(timezone.utc)


def compute_progressive_restriction(
    confirmed_violations_in_window: int,
    settings: Settings,
    now: datetime,
) -> tuple[int, datetime, bool]:
    """Compute (violation_number, restricted_until, manual_review_required) for a confirmed no-show.

    Policy (D-015):
    - 1st confirmed violation in rolling 12 months -> 30 days
    - 2nd confirmed violation in rolling 12 months -> 60 days
    - 3rd+ confirmed violation in rolling 12 months -> 90 days + manual_review_required=True
    - Never issues a permanent ban.
    """
    if confirmed_violations_in_window < 1:
        raise ValueError("confirmed_violations_in_window must be >= 1")

    violation_number = int(confirmed_violations_in_window)
    if violation_number == 1:
        days = settings.RESTRICTION_DAYS_1ST
    elif violation_number == 2:
        days = settings.RESTRICTION_DAYS_2ND
    else:
        days = settings.RESTRICTION_DAYS_3RD

    manual_review_required = violation_number >= 3
    restricted_until = _ensure_utc(now) + timedelta(days=days)
    return violation_number, restricted_until, manual_review_required


def is_restriction_active(
    restriction: Mapping[str, Any] | None,
    now: datetime,
) -> bool:
    """Return True only when a restriction is active, not overturned, and not expired."""
    if restriction is None:
        return False
    if restriction.get("status") != "active":
        return False
    if restriction.get("overturned_at") is not None:
        return False
    restricted_until = restriction.get("restricted_until")
    if not isinstance(restricted_until, datetime):
        return False
    return _ensure_utc(restricted_until) > _ensure_utc(now)


def raise_if_restricted(
    active_restriction: Mapping[str, Any] | None,
    blocked_action: str,
    now: datetime,
) -> None:
    """Raise 403 ACCOUNT_RESTRICTED when an active, non-expired restriction applies."""
    if not is_restriction_active(active_restriction, now):
        return

    assert active_restriction is not None
    restricted_until = _ensure_utc(active_restriction["restricted_until"])
    raise AppError(
        status_code=403,
        code="ACCOUNT_RESTRICTED",
        message="Your account is temporarily restricted from this action.",
        details={
            "restriction_id": str(active_restriction["id"]),
            "restriction_reason": active_restriction.get("reason"),
            "restricted_until": restricted_until.isoformat(),
            "blocked_action": blocked_action,
            "appeal_status": active_restriction.get("appeal_status"),
        },
    )
