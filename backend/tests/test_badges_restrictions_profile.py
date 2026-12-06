"""Functional tests for badges, no-show restrictions, appeals, moderation auth, and profile lifecycle."""

from datetime import datetime, timedelta, timezone
import io
import json
from typing import Any
from uuid import UUID, uuid4

from fastapi.testclient import TestClient
import httpx
import jwt
from PIL import Image
import pytest

from app.ai.image_sanitizer import sanitize_avatar_bytes
from app.core.config import Settings
from app.core.errors import AppError
from app.main import create_app
from app.services.badge_service import BADGE_CATALOG, evaluate_user_badges
from app.services.restriction_service import (
    compute_progressive_restriction,
    raise_if_restricted,
)
from app.services.storage_service import AuthAdminService, SupabaseStorageService

_TEST_JWT_SECRET = "test-jwt-secret-key-for-envirowatch-badges-restrictions"


def _make_jwt(user_id: UUID, email: str | None = None) -> str:
    now = datetime.now(timezone.utc)
    payload: dict[str, Any] = {
        "sub": str(user_id),
        "aud": "authenticated",
        "exp": int((now + timedelta(minutes=15)).timestamp()),
    }
    if email is not None:
        payload["email"] = email
    return jwt.encode(payload, _TEST_JWT_SECRET, algorithm="HS256")


def _make_png_bytes(width: int = 800, height: int = 400) -> bytes:
    img = Image.new("RGB", (width, height), color=(20, 140, 90))
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()


def _make_jpeg_with_exif() -> bytes:
    img = Image.new("RGB", (640, 480), color=(40, 100, 180))
    exif = Image.Exif()
    exif[0x010F] = "CameraMake"
    exif[0x0110] = "CameraModel"
    exif[0x0112] = 6
    buf = io.BytesIO()
    img.save(buf, format="JPEG", exif=exif)
    return buf.getvalue()


class FakeStorage:
    def __init__(self) -> None:
        self.objects: dict[str, bytes] = {}
        self.deleted_paths: list[str] = []

    async def upload_private_image(
        self,
        storage_path: str,
        content: bytes,
        mime_type: str,
        *,
        upsert: bool = False,
    ) -> str:
        self.objects[storage_path] = content
        return storage_path

    async def create_signed_url(self, storage_path: str, expires_in: int | None = None) -> str:
        return f"https://storage.example/signed/{storage_path}"

    async def delete_private_object(self, storage_path: str) -> None:
        self.deleted_paths.append(storage_path)
        self.objects.pop(storage_path, None)


class FakeAuthAdmin:
    def __init__(self, expected_password: str = "correct-horse-battery") -> None:
        self.expected_password = expected_password
        self.deleted_user_ids: list[UUID] = []

    async def verify_password_and_delete_auth_user(
        self,
        *,
        email: str | None,
        password: str,
        user_id: UUID,
    ) -> None:
        if password != self.expected_password:
            raise AppError(
                code="AUTH_REQUIRED",
                message="Invalid password for account deletion.",
                status_code=401,
            )
        self.deleted_user_ids.append(user_id)


class FakeProfileModerationRepo:
    """In-memory repository faithfully mirroring SQL rules for TASK-013/014."""

    def __init__(self) -> None:
        self.profiles: dict[UUID, dict[str, Any]] = {}
        self.user_roles: dict[UUID, set[str]] = {}
        self.ngo_members: dict[tuple[UUID, UUID], str] = {}
        self.reports: dict[UUID, dict[str, Any]] = {}
        self.projects: dict[UUID, dict[str, Any]] = {}
        self.applications: dict[UUID, dict[str, Any]] = {}
        self.attendance: dict[UUID, dict[str, Any]] = {}
        self.allegations: dict[UUID, dict[str, Any]] = {}
        self.restrictions: dict[UUID, dict[str, Any]] = {}
        self.appeals: dict[UUID, dict[str, Any]] = {}
        self.notifications: list[dict[str, Any]] = []
        self.deletion_audits: dict[UUID, dict[str, Any]] = {}

    async def get_profile(self, user_id: UUID) -> dict[str, Any] | None:
        return self.profiles.get(user_id)

    async def ensure_user_not_restricted(
        self, *, user_id: UUID, blocked_action: str
    ) -> None:
        now = datetime.now(timezone.utc)
        candidates = [
            r
            for r in self.restrictions.values()
            if r["user_id"] == user_id
            and r["status"] == "active"
            and r.get("overturned_at") is None
        ]
        candidates.sort(key=lambda r: r["restricted_until"], reverse=True)
        active = candidates[0] if candidates else None
        if active is not None:
            appeal = next(
                (a["status"] for a in self.appeals.values() if a["restriction_id"] == active["id"]),
                None,
            )
            active = {**active, "appeal_status": appeal}
        raise_if_restricted(active, blocked_action, now)

    async def get_map_features(self, **kwargs: Any) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
        return [], []

    async def list_cleanup_projects(self, **kwargs: Any) -> list[dict[str, Any]]:
        return []

    async def list_user_alerts(self, **kwargs: Any) -> list[dict[str, Any]]:
        return []

    async def apply_for_cleanup(
        self,
        *,
        project_id: UUID,
        user_id: UUID,
        role_name: str,
        participation_type: str,
    ) -> dict[str, Any]:
        app_id = uuid4()
        rec = {
            "id": app_id,
            "project_id": project_id,
            "user_id": user_id,
            "role_name": role_name,
            "participation_type": participation_type,
            "status": "applied",
            "is_original_reporter": False,
            "cancelled_at": None,
            "created_at": datetime.now(timezone.utc),
        }
        self.applications[app_id] = rec
        return rec

    async def cancel_cleanup_application(
        self, *, project_id: UUID, user_id: UUID
    ) -> dict[str, Any]:
        now = datetime.now(timezone.utc)
        app_row = next(
            (
                a
                for a in self.applications.values()
                if a["project_id"] == project_id and a["user_id"] == user_id
            ),
            None,
        )
        if app_row is None:
            raise AppError(code="RESOURCE_NOT_FOUND", message="Not found.", status_code=404)
        deadline = app_row.get("cancellation_deadline") or self.projects[project_id]["scheduled_start"]
        if deadline is not None and now > deadline:
            raise AppError(
                code="REPORT_CONFLICT",
                message="Cancellation deadline has passed.",
                status_code=409,
            )
        app_row["status"] = "cancelled"
        app_row["cancelled_at"] = now
        return app_row

    async def submit_no_show_allegation(
        self,
        *,
        project_id: UUID,
        actor_user_id: UUID,
        application_id: UUID,
        reason: str,
        evidence_summary: str,
    ) -> dict[str, Any]:
        project = self.projects.get(project_id)
        if project is None:
            raise AppError(code="RESOURCE_NOT_FOUND", message="Project not found.", status_code=404)
        if (project["ngo_id"], actor_user_id) not in self.ngo_members:
            raise AppError(code="FORBIDDEN", message="NGO membership required.", status_code=403)
        app_row = self.applications.get(application_id)
        if app_row is None or app_row["project_id"] != project_id:
            raise AppError(code="RESOURCE_NOT_FOUND", message="App not found.", status_code=404)
        if app_row["status"] == "cancelled":
            raise AppError(
                code="REPORT_CONFLICT",
                message="Cannot submit a no-show allegation for a cancelled application.",
                status_code=409,
            )
        if any(a["application_id"] == application_id for a in self.allegations.values()):
            raise AppError(
                code="REPORT_CONFLICT",
                message="A no-show allegation already exists for this application.",
                status_code=409,
            )
        allegation_id = uuid4()
        rec = {
            "id": allegation_id,
            "application_id": application_id,
            "project_id": project_id,
            "user_id": app_row["user_id"],
            "ngo_id": project["ngo_id"],
            "reported_by": actor_user_id,
            "reason": reason,
            "evidence_summary": evidence_summary,
            "status": "alleged",
            "created_at": datetime.now(timezone.utc),
        }
        self.allegations[allegation_id] = rec
        self.notifications.append({"user_id": app_row["user_id"], "title": "No-show notice"})
        return rec

    def _require_independent_moderator(
        self, user_id: UUID, ngo_id: UUID | None, subject_user_id: UUID
    ) -> None:
        if not (self.user_roles.get(user_id, set()) & {"reviewer", "admin"}):
            raise AppError(
                code="FORBIDDEN",
                message="Independent reviewer or admin role is required.",
                status_code=403,
            )
        if user_id == subject_user_id:
            raise AppError(code="FORBIDDEN", message="Cannot decide own case.", status_code=403)
        if ngo_id is not None and (ngo_id, user_id) in self.ngo_members:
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
        now = datetime.now(timezone.utc)
        allegation = self.allegations.get(allegation_id)
        if allegation is None:
            raise AppError(code="RESOURCE_NOT_FOUND", message="Not found.", status_code=404)
        self._require_independent_moderator(
            reviewer_user_id, allegation["ngo_id"], allegation["user_id"]
        )
        if allegation["status"] != "alleged":
            raise AppError(code="REPORT_CONFLICT", message="Already decided.", status_code=409)

        allegation["status"] = "confirmed" if decision == "confirm" else "rejected"
        allegation["reviewed_by"] = reviewer_user_id
        allegation["reviewed_at"] = now

        restriction_data = None
        if decision == "confirm":
            self.applications[allegation["application_id"]]["status"] = "no_show"
            cutoff = now - timedelta(days=30 * settings.RESTRICTION_ROLLING_MONTHS)
            confirmed_in_window = sum(
                1
                for a in self.allegations.values()
                if a["user_id"] == allegation["user_id"]
                and a["status"] == "confirmed"
                and a["created_at"] >= cutoff
            )
            violation_num, restricted_until, manual_review = compute_progressive_restriction(
                confirmed_in_window, settings, now
            )
            rest_id = uuid4()
            restriction_data = {
                "id": rest_id,
                "user_id": allegation["user_id"],
                "allegation_id": allegation_id,
                "violation_number": violation_num,
                "reason": allegation["reason"],
                "restricted_from": now,
                "restricted_until": restricted_until,
                "manual_review_required": manual_review,
                "status": "active",
                "overturned_at": None,
            }
            self.restrictions[rest_id] = restriction_data

        return {
            "allegation_id": allegation_id,
            "status": allegation["status"],
            "reviewed_by": reviewer_user_id,
            "reviewed_at": now,
            "restriction": restriction_data,
        }

    async def submit_restriction_appeal(
        self,
        *,
        restriction_id: UUID,
        user_id: UUID,
        appeal_reason: str,
    ) -> dict[str, Any]:
        restriction = self.restrictions.get(restriction_id)
        if restriction is None:
            raise AppError(code="RESOURCE_NOT_FOUND", message="Not found.", status_code=404)
        if restriction["user_id"] != user_id:
            raise AppError(code="FORBIDDEN", message="Owner only.", status_code=403)
        appeal_id = uuid4()
        rec = {
            "id": appeal_id,
            "restriction_id": restriction_id,
            "allegation_id": restriction["allegation_id"],
            "user_id": user_id,
            "appeal_reason": appeal_reason,
            "status": "submitted",
            "created_at": datetime.now(timezone.utc),
        }
        self.appeals[appeal_id] = rec
        return rec

    async def decide_restriction_appeal(
        self,
        *,
        appeal_id: UUID,
        reviewer_user_id: UUID,
        decision: str,
        reviewer_notes: str | None,
    ) -> dict[str, Any]:
        now = datetime.now(timezone.utc)
        appeal = self.appeals.get(appeal_id)
        if appeal is None:
            raise AppError(code="RESOURCE_NOT_FOUND", message="Not found.", status_code=404)
        allegation = self.allegations.get(appeal["allegation_id"])
        ngo_id = allegation["ngo_id"] if allegation else None
        self._require_independent_moderator(reviewer_user_id, ngo_id, appeal["user_id"])
        appeal["status"] = "approved" if decision == "approve" else "rejected"
        restriction_status = "active"
        if decision == "approve":
            restriction_status = "overturned"
            rest = self.restrictions[appeal["restriction_id"]]
            rest["status"] = "overturned"
            rest["overturned_at"] = now
            if allegation is not None:
                allegation["status"] = "overturned"
        return {
            "appeal_id": appeal_id,
            "restriction_id": appeal["restriction_id"],
            "status": appeal["status"],
            "restriction_status": restriction_status,
            "reviewed_by": reviewer_user_id,
            "reviewed_at": now,
        }

    async def get_profile_dashboard(self, *, user_id: UUID) -> dict[str, Any] | None:
        profile = self.profiles.get(user_id)
        if profile is None:
            return None
        user_reports = [r for r in self.reports.values() if r["user_id"] == user_id]
        user_apps = [a for a in self.applications.values() if a["user_id"] == user_id]
        att_records = []
        ngo_history = []
        for a in user_apps:
            proj = self.projects[a["project_id"]]
            att = self.attendance.get(a["id"])
            if att is not None:
                att_records.append({**att, "project_status": proj["project_status"]})
            ngo_history.append(
                {
                    "project_id": proj["id"],
                    "project_title": proj["title"],
                    "ngo_name": proj["ngo_name"],
                    "project_status": proj["project_status"],
                    "application_status": a["status"],
                    "participation_type": a["participation_type"],
                    "role_name": a["role_name"],
                    "verified_hours": float(att["verified_hours"]) if att else 0.0,
                    "training_completed": bool(att["training_completed"]) if att else False,
                    "training_code": att.get("training_code") if att else None,
                    "certificate_issued": bool(att["certificate_issued"]) if att else False,
                    "compensation_status": att.get("compensation_status") if att else None,
                    "payout_amount_inr": float(att["payout_amount_inr"]) if att else 0.0,
                    "scheduled_start": proj["scheduled_start"],
                    "scheduled_end": proj["scheduled_end"],
                }
            )
        evaluation = evaluate_user_badges(user_reports, att_records)
        my_reports = [
            {
                "id": r["id"],
                "category": r.get("category"),
                "status": r["status"],
                "reportability": r.get("reportability"),
                "public_location": r["public_location"],
                "observed_at": r["observed_at"],
                "created_at": r["created_at"],
                "cluster_id": r.get("cluster_id"),
            }
            for r in user_reports
        ]
        return {
            "profile": profile,
            "stats": {
                "verified_reports_count": evaluation.verified_reports_count,
                "completed_cleanups_count": evaluation.completed_cleanups_count,
                "total_verified_hours": sum(h["verified_hours"] for h in ngo_history),
                "earned_badges_count": len(evaluation.earned_codes),
            },
            "badges": [{**item, "earned_at": None} for item in evaluation.badge_items_with_progress],
            "my_reports": my_reports,
            "ngo_history": ngo_history,
            "active_restriction": None,
        }

    async def update_profile_avatar(
        self, *, user_id: UUID, avatar_storage_path: str | None
    ) -> dict[str, Any]:
        profile = self.profiles.get(user_id)
        if profile is None:
            raise AppError(code="RESOURCE_NOT_FOUND", message="Profile not found.", status_code=404)
        prev = profile.get("avatar_storage_path")
        profile["avatar_storage_path"] = avatar_storage_path
        return {"previous_avatar_storage_path": prev}

    async def get_deletion_audit(self, *, user_id: UUID) -> dict[str, Any] | None:
        return self.deletion_audits.get(user_id)

    async def finalize_account_deletion(
        self, *, user_id: UUID, avatar_deleted: bool
    ) -> dict[str, Any]:
        now = datetime.now(timezone.utc)
        anon_name = f"deleted_user_{str(user_id).replace('-', '')[:12]}"
        for app_row in self.applications.values():
            proj = self.projects[app_row["project_id"]]
            if (
                app_row["user_id"] == user_id
                and app_row["status"] in ("applied", "accepted", "confirmed", "selected")
                and proj["project_status"] not in ("completed", "cancelled")
            ):
                app_row["status"] = "cancelled"
                app_row["cancelled_at"] = now
        self.notifications = [n for n in self.notifications if n["user_id"] != user_id]
        profile = self.profiles.setdefault(
            user_id,
            {"user_id": user_id, "created_at": now},
        )
        profile["username"] = anon_name
        profile["display_name"] = "Deleted User"
        profile["avatar_storage_path"] = None
        profile["is_deleted"] = True
        profile["deleted_at"] = now
        audit = {
            "user_id": user_id,
            "anonymized_username": anon_name,
            "auth_deleted": True,
            "avatar_deleted": avatar_deleted,
            "deleted_at": now,
        }
        self.deletion_audits[user_id] = audit
        return audit


def _build_test_client(
    repo: FakeProfileModerationRepo,
    storage: FakeStorage | None = None,
    auth_admin: FakeAuthAdmin | None = None,
) -> TestClient:
    settings = Settings(
        SUPABASE_JWT_SECRET=_TEST_JWT_SECRET,
        SUPABASE_JWT_ALGORITHM="HS256",
        SUPABASE_URL=None,
    )
    app = create_app()
    app.state.settings = settings
    app.state.report_repository = repo
    app.state.storage_service = storage or FakeStorage()
    app.state.auth_admin_service = auth_admin or FakeAuthAdmin()
    return TestClient(app)


# ---------------------------------------------------------------------------
# 1. Badges unit + recalculation/revocation tests
# ---------------------------------------------------------------------------


def test_badges_reporting_milestones_deduplication_and_filtering() -> None:
    assert len(BADGE_CATALOG) == 13
    shared_cluster = uuid4()
    reports: list[dict[str, Any]] = [
        # Two reports in the same cluster -> count once!
        {"report_id": uuid4(), "cluster_id": shared_cluster, "status": "verified", "reportability": "reportable"},
        {"report_id": uuid4(), "cluster_id": shared_cluster, "status": "verified", "reportability": "reportable"},
        # Excluded statuses / reportability
        {"report_id": uuid4(), "cluster_id": None, "status": "verified", "reportability": "not_reportable"},
        {"report_id": uuid4(), "cluster_id": None, "status": "rejected", "reportability": "reportable"},
        {"report_id": uuid4(), "cluster_id": None, "status": "pending_human_review", "reportability": "uncertain"},
    ]
    res1 = evaluate_user_badges(reports, [])
    assert res1.verified_reports_count == 1
    assert "first_observer" in res1.earned_codes
    assert "community_watcher" not in res1.earned_codes

    # Add 4 more distinct verified incidents -> total 5
    for _ in range(4):
        reports.append(
            {"report_id": uuid4(), "cluster_id": uuid4(), "status": "cleanup_in_progress", "reportability": "reportable"}
        )
    res5 = evaluate_user_badges(reports, [])
    assert res5.verified_reports_count == 5
    assert "community_watcher" in res5.earned_codes
    assert "environmental_sentinel" not in res5.earned_codes

    # Add 5 more -> total 10
    for _ in range(5):
        reports.append(
            {"report_id": uuid4(), "cluster_id": uuid4(), "status": "resolved", "reportability": "reportable"}
        )
    res10 = evaluate_user_badges(reports, [])
    assert res10.verified_reports_count == 10
    assert "environmental_sentinel" in res10.earned_codes

    # Later invalidation (e.g. rejected) revokes environmental_sentinel
    reports[-1]["status"] = "rejected"
    res_revoked = evaluate_user_badges(reports, [])
    assert res_revoked.verified_reports_count == 9
    assert "environmental_sentinel" in res_revoked.revoked_codes
    assert "environmental_sentinel" not in res_revoked.earned_codes


def test_badges_cleanup_and_training_verification() -> None:
    attendance = [
        # Incomplete project -> does NOT count
        {
            "project_id": uuid4(),
            "project_status": "in_progress",
            "verified_hours": 3.0,
            "training_completed": False,
            "training_code": "environmental_safety_trained",
        },
        # Completed project with 0 hours -> does NOT count
        {
            "project_id": uuid4(),
            "project_status": "completed",
            "verified_hours": 0.0,
            "training_completed": False,
            "training_code": None,
        },
        # Completed unpaid volunteer cleanup with verified_hours > 0 & verified training -> counts!
        {
            "project_id": uuid4(),
            "project_status": "completed",
            "verified_hours": 2.5,
            "training_completed": True,
            "training_code": "environmental_safety_trained",
        },
    ]
    res = evaluate_user_badges([], attendance)
    assert res.completed_cleanups_count == 1
    assert "first_responder" in res.earned_codes
    assert "environmental_safety_trained" in res.earned_codes
    assert "waste_segregation_learner" not in res.earned_codes


# ---------------------------------------------------------------------------
# 2. No-shows, progressive restrictions, appeals & expiry
# ---------------------------------------------------------------------------


def test_progressive_restriction_and_expiry_rules() -> None:
    settings = Settings()
    now = datetime(2026, 12, 6, 12, 0, tzinfo=timezone.utc)

    v1, until1, manual1 = compute_progressive_restriction(1, settings, now)
    assert (v1, until1, manual1) == (1, now + timedelta(days=30), False)

    v2, until2, manual2 = compute_progressive_restriction(2, settings, now)
    assert (v2, until2, manual2) == (2, now + timedelta(days=60), False)

    v3, until3, manual3 = compute_progressive_restriction(3, settings, now)
    assert (v3, until3, manual3) == (3, now + timedelta(days=90), True)

    # Expired restriction automatically restores access
    expired = {
        "id": uuid4(),
        "status": "active",
        "overturned_at": None,
        "restricted_until": now - timedelta(seconds=1),
        "reason": "no_show",
    }
    raise_if_restricted(expired, "report_analyze", now)


def test_noshow_lifecycle_cancellation_duplicate_escalation_and_appeal() -> None:
    repo = FakeProfileModerationRepo()
    client = _build_test_client(repo)

    citizen_id = uuid4()
    ngo_id = uuid4()
    ngo_sup_id = uuid4()
    reviewer_id = uuid4()
    repo.user_roles[reviewer_id] = {"reviewer"}
    repo.ngo_members[(ngo_id, ngo_sup_id)] = "supervisor"

    # Cancelled before deadline -> cannot be flagged as no-show
    proj_cancel = uuid4()
    repo.projects[proj_cancel] = {
        "id": proj_cancel,
        "ngo_id": ngo_id,
        "title": "Cancel Cleanup",
        "ngo_name": "Green Watch",
        "project_status": "open_for_registration",
        "scheduled_start": datetime.now(timezone.utc) + timedelta(days=3),
        "scheduled_end": datetime.now(timezone.utc) + timedelta(days=3, hours=3),
    }
    app_cancel = uuid4()
    repo.applications[app_cancel] = {
        "id": app_cancel,
        "project_id": proj_cancel,
        "user_id": citizen_id,
        "role_name": "Volunteer",
        "participation_type": "volunteer_unpaid",
        "status": "applied",
        "is_original_reporter": False,
        "cancellation_deadline": datetime.now(timezone.utc) + timedelta(days=1),
        "created_at": datetime.now(timezone.utc),
    }
    cancel_resp = client.post(
        f"/api/v1/cleanups/{proj_cancel}/cancel",
        headers={"Authorization": f"Bearer {_make_jwt(citizen_id)}"},
    )
    assert cancel_resp.status_code == 200
    assert cancel_resp.json()["status"] == "cancelled"

    blocked_allegation = client.post(
        f"/api/v1/cleanups/{proj_cancel}/no-show",
        headers={"Authorization": f"Bearer {_make_jwt(ngo_sup_id)}"},
        json={
            "application_id": str(app_cancel),
            "reason": "Absent",
            "evidence_summary": "Did not attend",
        },
    )
    assert blocked_allegation.status_code == 409

    # Create 3 projects to test 1st -> 30d, 2nd -> 60d, 3rd -> 90d + manual_review
    allegation_ids: list[str] = []
    restriction_ids: list[str] = []
    for idx in range(3):
        pid = uuid4()
        aid = uuid4()
        repo.projects[pid] = {
            "id": pid,
            "ngo_id": ngo_id,
            "title": f"Cleanup {idx}",
            "ngo_name": "Green Watch",
            "project_status": "in_progress",
            "scheduled_start": datetime.now(timezone.utc),
            "scheduled_end": datetime.now(timezone.utc) + timedelta(hours=3),
        }
        repo.applications[aid] = {
            "id": aid,
            "project_id": pid,
            "user_id": citizen_id,
            "role_name": "Volunteer",
            "participation_type": "paid",
            "status": "selected",
            "is_original_reporter": False,
            "created_at": datetime.now(timezone.utc),
        }
        al_resp = client.post(
            f"/api/v1/cleanups/{pid}/no-show",
            headers={"Authorization": f"Bearer {_make_jwt(ngo_sup_id)}"},
            json={
                "application_id": str(aid),
                "reason": f"Missed shift {idx + 1}",
                "evidence_summary": "Supervisor roll call",
            },
        )
        assert al_resp.status_code == 201
        assert len(repo.restrictions) == idx  # NGO allegation NEVER auto-restricts!

        # Duplicate allegation for same application is blocked
        dup_resp = client.post(
            f"/api/v1/cleanups/{pid}/no-show",
            headers={"Authorization": f"Bearer {_make_jwt(ngo_sup_id)}"},
            json={
                "application_id": str(aid),
                "reason": "Duplicate",
                "evidence_summary": "Duplicate",
            },
        )
        assert dup_resp.status_code == 409

        al_id = al_resp.json()["id"]
        allegation_ids.append(al_id)

        dec_resp = client.post(
            f"/api/v1/moderation/no-shows/{al_id}/decide",
            headers={"Authorization": f"Bearer {_make_jwt(reviewer_id)}"},
            json={"decision": "confirm"},
        )
        assert dec_resp.status_code == 200
        rest = dec_resp.json()["restriction"]
        assert rest["violation_number"] == idx + 1
        assert rest["manual_review_required"] is (idx + 1 >= 3)
        restriction_ids.append(rest["id"])

    # Appeal approved removes restriction
    appeal_resp = client.post(
        f"/api/v1/restrictions/{restriction_ids[-1]}/appeal",
        headers={"Authorization": f"Bearer {_make_jwt(citizen_id)}"},
        json={"appeal_reason": "Medical emergency documented"},
    )
    assert appeal_resp.status_code == 201
    appeal_id = appeal_resp.json()["id"]

    approve_resp = client.post(
        f"/api/v1/moderation/appeals/{appeal_id}/decide",
        headers={"Authorization": f"Bearer {_make_jwt(reviewer_id)}"},
        json={"decision": "approve", "reviewer_notes": "Verified hospital note"},
    )
    assert approve_resp.status_code == 200
    assert approve_resp.json()["restriction_status"] == "overturned"


# ---------------------------------------------------------------------------
# 3. API Authorization & Restriction Enforcement (zero Groq calls!)
# ---------------------------------------------------------------------------


def test_restricted_user_blocked_before_groq_and_allowed_reads(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    repo = FakeProfileModerationRepo()
    client = _build_test_client(repo)
    user_id = uuid4()
    repo.profiles[user_id] = {
        "user_id": user_id,
        "username": "restricted_user",
        "display_name": "Restricted",
        "avatar_storage_path": None,
        "is_deleted": False,
        "created_at": datetime.now(timezone.utc),
    }
    now = datetime.now(timezone.utc)
    rest_id = uuid4()
    repo.restrictions[rest_id] = {
        "id": rest_id,
        "user_id": user_id,
        "allegation_id": None,
        "violation_number": 1,
        "reason": "Confirmed no-show",
        "restricted_from": now,
        "restricted_until": now + timedelta(days=30),
        "manual_review_required": False,
        "status": "active",
        "overturned_at": None,
    }

    groq_calls = 0

    async def _fail_if_called(*args: Any, **kwargs: Any) -> dict[str, Any]:
        nonlocal groq_calls
        groq_calls += 1
        raise AssertionError("Groq must not be called for restricted users")

    monkeypatch.setattr("app.api.v1.reports.run_vision_analysis", _fail_if_called)

    headers = {"Authorization": f"Bearer {_make_jwt(user_id)}"}
    analyze_resp = client.post(
        "/api/v1/reports/analyze",
        headers=headers,
        files={"image": ("hazard.png", _make_png_bytes(), "image/png")},
        data={
            "latitude": "19.076",
            "longitude": "72.8777",
            "location_source": "gps",
            "observed_at": now.isoformat(),
            "idempotency_key": "restricted-test-1",
        },
    )
    assert analyze_resp.status_code == 403
    assert analyze_resp.json()["error"]["code"] == "ACCOUNT_RESTRICTED"
    assert groq_calls == 0

    finalize_resp = client.post(
        "/api/v1/reports",
        headers=headers,
        json={
            "report_id": str(uuid4()),
            "idempotency_key": "restricted-finalize-1",
            "category": "stagnant_water",
            "user_description": "Test",
            "latitude": 19.076,
            "longitude": 72.8777,
            "location_source": "gps",
            "observed_at": now.isoformat(),
        },
    )
    assert finalize_resp.status_code == 403
    assert finalize_resp.json()["error"]["code"] == "ACCOUNT_RESTRICTED"

    apply_resp = client.post(
        f"/api/v1/cleanups/{uuid4()}/apply",
        headers=headers,
        json={"role_name": "Volunteer", "participation_type": "volunteer_unpaid"},
    )
    assert apply_resp.status_code == 403
    assert apply_resp.json()["error"]["code"] == "ACCOUNT_RESTRICTED"

    # Read endpoints and profile dashboard remain accessible while restricted
    assert (
        client.get(
            "/api/v1/map/features?min_lat=19.0&min_lng=72.8&max_lat=19.1&max_lng=72.9",
            headers=headers,
        ).status_code
        == 200
    )
    assert client.get("/api/v1/cleanups", headers=headers).status_code == 200
    assert client.get("/api/v1/alerts", headers=headers).status_code == 200
    assert client.get("/api/v1/profile/dashboard", headers=headers).status_code == 200


def test_ordinary_user_and_own_ngo_member_cannot_decide_moderation() -> None:
    repo = FakeProfileModerationRepo()
    client = _build_test_client(repo)

    citizen_id = uuid4()
    ngo_id = uuid4()
    ngo_reviewer_id = uuid4()
    repo.user_roles[ngo_reviewer_id] = {"reviewer"}
    repo.ngo_members[(ngo_id, ngo_reviewer_id)] = "coordinator"

    al_id = uuid4()
    repo.allegations[al_id] = {
        "id": al_id,
        "application_id": uuid4(),
        "project_id": uuid4(),
        "user_id": uuid4(),
        "ngo_id": ngo_id,
        "reported_by": uuid4(),
        "reason": "No show",
        "evidence_summary": "Roll call",
        "status": "alleged",
        "created_at": datetime.now(timezone.utc),
    }

    # Ordinary user -> 403 FORBIDDEN
    r_citizen = client.post(
        f"/api/v1/moderation/no-shows/{al_id}/decide",
        headers={"Authorization": f"Bearer {_make_jwt(citizen_id)}"},
        json={"decision": "confirm"},
    )
    assert r_citizen.status_code == 403

    # Reviewer who belongs to the same NGO -> 403 FORBIDDEN
    r_ngo_rev = client.post(
        f"/api/v1/moderation/no-shows/{al_id}/decide",
        headers={"Authorization": f"Bearer {_make_jwt(ngo_reviewer_id)}"},
        json={"decision": "confirm"},
    )
    assert r_ngo_rev.status_code == 403


# ---------------------------------------------------------------------------
# 4. Profile, Avatar, Dashboard Privacy, and Account Deletion
# ---------------------------------------------------------------------------


def test_avatar_upload_delete_and_dashboard_privacy() -> None:
    repo = FakeProfileModerationRepo()
    storage = FakeStorage()
    client = _build_test_client(repo, storage=storage)

    user_id = uuid4()
    now = datetime.now(timezone.utc)
    repo.profiles[user_id] = {
        "user_id": user_id,
        "username": "eco_citizen",
        "display_name": "Eco Citizen",
        "avatar_storage_path": None,
        "is_deleted": False,
        "created_at": now,
    }
    report_id = uuid4()
    repo.reports[report_id] = {
        "id": report_id,
        "user_id": user_id,
        "category": "garbage_accumulation",
        "status": "verified",
        "reportability": "reportable",
        "public_location": {"latitude": 19.08, "longitude": 72.88},
        "location_exact": {"latitude": 19.07612, "longitude": 72.87742},
        "storage_path": f"reports/{user_id}/{report_id}.jpg",
        "original_sha256": "secret-hash",
        "observed_at": now,
        "created_at": now,
        "cluster_id": uuid4(),
    }

    headers = {"Authorization": f"Bearer {_make_jwt(user_id)}"}

    # Verify sanitize_avatar_bytes produces 512x512 EXIF-stripped JPEG
    sanitized_avatar = sanitize_avatar_bytes(_make_jpeg_with_exif())
    assert (sanitized_avatar.width, sanitized_avatar.height) == (512, 512)
    with Image.open(io.BytesIO(sanitized_avatar.sanitized_bytes)) as img:
        assert len(img.getexif()) == 0

    up_resp = client.post(
        "/api/v1/profile/avatar",
        headers=headers,
        files={"image": ("avatar.jpg", _make_jpeg_with_exif(), "image/jpeg")},
    )
    assert up_resp.status_code == 200
    avatar_path = up_resp.json()["avatar_storage_path"]
    assert avatar_path.startswith(f"avatars/{user_id}/")
    assert not avatar_path.startswith("reports/")

    dash_resp = client.get("/api/v1/profile/dashboard", headers=headers)
    assert dash_resp.status_code == 200
    dash = dash_resp.json()
    assert len(dash["my_reports"]) == 1
    report_item = dash["my_reports"][0]
    assert "location_exact" not in report_item
    assert "storage_path" not in report_item
    assert "original_sha256" not in report_item

    del_avatar = client.delete("/api/v1/profile/avatar", headers=headers)
    assert del_avatar.status_code == 200
    assert avatar_path in storage.deleted_paths


def test_account_deletion_anonymizes_preserves_records_and_is_idempotent() -> None:
    repo = FakeProfileModerationRepo()
    storage = FakeStorage()
    auth_admin = FakeAuthAdmin(expected_password="my-secret-password")
    client = _build_test_client(repo, storage=storage, auth_admin=auth_admin)

    user_id = uuid4()
    now = datetime.now(timezone.utc)
    avatar_key = f"avatars/{user_id}/avatar.jpg"
    storage.objects[avatar_key] = b"avatar"
    repo.profiles[user_id] = {
        "user_id": user_id,
        "username": "jane_doe",
        "display_name": "Jane Doe",
        "avatar_storage_path": avatar_key,
        "is_deleted": False,
        "created_at": now,
    }
    report_id = uuid4()
    repo.reports[report_id] = {
        "id": report_id,
        "user_id": user_id,
        "category": "stagnant_water",
        "status": "verified",
        "reportability": "reportable",
        "public_location": {"latitude": 19.08, "longitude": 72.88},
        "observed_at": now,
        "created_at": now,
        "cluster_id": None,
    }
    proj_id = uuid4()
    app_id = uuid4()
    repo.projects[proj_id] = {
        "id": proj_id,
        "ngo_id": uuid4(),
        "title": "Upcoming Cleanup",
        "ngo_name": "Green Watch",
        "project_status": "open_for_registration",
        "scheduled_start": now + timedelta(days=2),
        "scheduled_end": now + timedelta(days=2, hours=3),
    }
    repo.applications[app_id] = {
        "id": app_id,
        "project_id": proj_id,
        "user_id": user_id,
        "role_name": "Volunteer",
        "participation_type": "volunteer_unpaid",
        "status": "applied",
        "is_original_reporter": False,
        "created_at": now,
    }
    repo.notifications.append({"user_id": user_id, "title": "Alert"})

    headers = {"Authorization": f"Bearer {_make_jwt(user_id, email='jane@example.com')}"}

    # Wrong password rejected
    bad_pw = client.post(
        "/api/v1/profile/delete",
        headers=headers,
        json={"password": "wrong-password", "confirmation": "DELETE"},
    )
    assert bad_pw.status_code == 401
    assert repo.profiles[user_id]["is_deleted"] is False

    # Valid deletion
    ok = client.post(
        "/api/v1/profile/delete",
        headers=headers,
        json={"password": "my-secret-password", "confirmation": "DELETE"},
    )
    assert ok.status_code == 200
    body = ok.json()
    assert body["auth_deleted"] is True
    assert body["avatar_deleted"] is True
    assert body["idempotent"] is False
    assert repo.profiles[user_id]["is_deleted"] is True
    assert repo.profiles[user_id]["display_name"] == "Deleted User"
    assert repo.applications[app_id]["status"] == "cancelled"
    assert len(repo.notifications) == 0
    assert report_id in repo.reports  # Report preserved without orphaning
    assert auth_admin.deleted_user_ids == [user_id]

    # Idempotent retry returns 200 without re-deleting auth user
    retry = client.post(
        "/api/v1/profile/delete",
        headers=headers,
        json={"password": "my-secret-password", "confirmation": "DELETE"},
    )
    assert retry.status_code == 200
    assert retry.json()["idempotent"] is True
    assert auth_admin.deleted_user_ids == [user_id]


@pytest.mark.anyio
async def test_auth_admin_and_storage_delete_http_calls() -> None:
    calls: list[tuple[str, str]] = []

    def handler(request: httpx.Request) -> httpx.Response:
        calls.append((request.method, str(request.url)))
        if request.url.path.endswith("/auth/v1/token"):
            return httpx.Response(200, json={"access_token": "tok"})
        if request.method == "DELETE":
            return httpx.Response(200, json={"ok": True})
        return httpx.Response(404)

    transport = httpx.MockTransport(handler)
    settings = Settings(
        SUPABASE_URL="https://example.supabase.co",
        SUPABASE_PUBLISHABLE_KEY="pub-key",
        SUPABASE_SECRET_KEY="sec-key",
        SUPABASE_STORAGE_BUCKET="report-media",
    )
    uid = uuid4()
    auth_admin = AuthAdminService(settings, transport=transport)
    await auth_admin.verify_password_and_delete_auth_user(
        email="user@example.com",
        password="pw",
        user_id=uid,
    )
    storage = SupabaseStorageService(settings, transport=transport)
    await storage.delete_private_object(f"avatars/{uid}/avatar.jpg")

    assert any(m == "POST" and "/auth/v1/token" in u for m, u in calls)
    assert any(m == "DELETE" and f"/auth/v1/admin/users/{uid}" in u for m, u in calls)
    assert any(m == "DELETE" and f"/storage/v1/object/report-media/avatars/{uid}/avatar.jpg" in u for m, u in calls)
