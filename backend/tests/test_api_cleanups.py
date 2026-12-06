"""API integration tests for report verification and NGO cleanup lifecycle endpoints."""

from datetime import datetime, timedelta, timezone
from typing import Any
from uuid import UUID, uuid4

from fastapi.testclient import TestClient
import jwt

from app.core.config import Settings
from app.core.errors import AppError
from app.main import create_app
from app.services.geo_privacy import generalize_coordinates, haversine_distance_metres

_TEST_JWT_SECRET = "test-jwt-secret-key-for-envirowatch-cleanups"


def _make_jwt(user_id: UUID) -> str:
    now = datetime.now(timezone.utc)
    payload = {
        "sub": str(user_id),
        "aud": "authenticated",
        "exp": int((now + timedelta(minutes=15)).timestamp()),
    }
    return jwt.encode(payload, _TEST_JWT_SECRET, algorithm="HS256")


class FakeCleanupRepo:
    """Isolated in-memory repository implementing TASK-010 verification & cleanup rules."""

    def __init__(self) -> None:
        self.user_roles: dict[UUID, set[str]] = {}
        self.ngo_partners: dict[UUID, dict[str, Any]] = {}
        self.ngo_members: dict[tuple[UUID, UUID], str] = {}
        self.reports: dict[UUID, dict[str, Any]] = {}
        self.verifications: list[dict[str, Any]] = []
        self.clusters: dict[UUID, dict[str, Any]] = {}
        self.cluster_reports: dict[UUID, set[UUID]] = {}
        self.risk_assessments: dict[UUID, dict[str, Any]] = {}
        self.projects: dict[UUID, dict[str, Any]] = {}
        self.applications: dict[UUID, dict[str, Any]] = {}
        self.attendance: dict[UUID, dict[str, Any]] = {}
        self.completions: dict[UUID, dict[str, Any]] = {}

    def _is_original_reporter(self, cluster_id: UUID, user_id: UUID) -> bool:
        for report_id in self.cluster_reports.get(cluster_id, set()):
            report = self.reports.get(report_id)
            if report and report["user_id"] == user_id:
                return True
        return False

    def _project_dto(self, project: dict[str, Any], user_id: UUID) -> dict[str, Any]:
        cluster = self.clusters[project["cluster_id"]]
        ngo = self.ngo_partners[project["ngo_id"]]
        return {
            "id": project["id"],
            "cluster_id": project["cluster_id"],
            "ngo_id": project["ngo_id"],
            "ngo_name": ngo["name"],
            "title": project["title"],
            "public_location": {
                "latitude": project["public_lat"],
                "longitude": project["public_lng"],
            },
            "scheduled_start": project["scheduled_start"],
            "scheduled_end": project["scheduled_end"],
            "safety_requirements": project["safety_requirements"],
            "participant_roles": project["participant_roles"],
            "budget_inr": project["budget_inr"],
            "funding_status": project["funding_status"],
            "project_status": project["project_status"],
            "overlap_review_required": project["overlap_review_required"],
            "remediation_status": cluster["remediation_status"],
            "user_is_original_reporter": self._is_original_reporter(
                project["cluster_id"], user_id
            ),
            "created_at": project["created_at"],
        }

    async def ensure_user_not_restricted(
        self, *, user_id: UUID, blocked_action: str
    ) -> None:
        return None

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
        roles = self.user_roles.get(reviewer_user_id, set()) & {
            "ngo_staff",
            "reviewer",
            "admin",
        }
        approved_ngos = {
            nid
            for (nid, uid), _ in self.ngo_members.items()
            if uid == reviewer_user_id
            and self.ngo_partners.get(nid, {}).get("verification_status") == "approved"
        }
        if not roles and not approved_ngos:
            raise AppError(
                code="FORBIDDEN",
                message="NGO staff or reviewer role required to verify reports.",
                status_code=403,
            )
        if ngo_id is not None:
            if self.ngo_partners.get(ngo_id, {}).get("verification_status") != "approved":
                raise AppError(
                    code="FORBIDDEN",
                    message="Verification NGO partner is not approved.",
                    status_code=403,
                )
            if not ({"reviewer", "admin"} & roles) and ngo_id not in approved_ngos:
                raise AppError(
                    code="FORBIDDEN",
                    message="Reviewer does not belong to the specified NGO partner.",
                    status_code=403,
                )

        report = self.reports.get(report_id)
        if report is None:
            raise AppError(code="RESOURCE_NOT_FOUND", message="Report not found.", status_code=404)

        next_status = (
            "verified"
            if decision == "verified"
            else "rejected"
            if decision == "rejected"
            else "pending_human_review"
        )
        report["status"] = next_status
        self.verifications.append(
            {
                "report_id": report_id,
                "reviewer_user_id": reviewer_user_id,
                "ngo_id": ngo_id,
                "decision": decision,
                "inspection_notes": inspection_notes,
            }
        )
        cluster_id: UUID | None = None
        if decision == "verified":
            cluster_id = report.get("target_cluster_id")
            if cluster_id is not None:
                self.cluster_reports.setdefault(cluster_id, set()).add(report_id)
        return {
            "report_id": report_id,
            "status": next_status,
            "decision": decision,
            "cluster_id": cluster_id,
        }

    async def list_cleanup_projects(self, *, user_id: UUID, limit: int = 50) -> list[dict[str, Any]]:
        items = list(self.projects.values())[:limit]
        return [self._project_dto(p, user_id) for p in items]

    async def get_cleanup_project(self, *, project_id: UUID, user_id: UUID) -> dict[str, Any] | None:
        project = self.projects.get(project_id)
        return self._project_dto(project, user_id) if project is not None else None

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
        ngo = self.ngo_partners.get(ngo_id)
        role = self.ngo_members.get((ngo_id, user_id))
        if ngo is None or role is None:
            raise AppError(
                code="FORBIDDEN",
                message="Approved NGO membership is required for this action.",
                status_code=403,
            )
        if ngo["verification_status"] != "approved":
            raise AppError(
                code="FORBIDDEN",
                message="NGO partner must be approved before proposing cleanups.",
                status_code=403,
            )

        cluster = self.clusters.get(cluster_id)
        if cluster is None:
            raise AppError(code="RESOURCE_NOT_FOUND", message="Cluster not found.", status_code=404)
        if cluster["status"] not in ("active", "ngo_approved"):
            raise AppError(
                code="REPORT_CONFLICT",
                message="Cluster is not eligible for a cleanup project.",
                status_code=409,
            )

        for existing in self.projects.values():
            if (
                existing["cluster_id"] == cluster_id
                and existing["project_status"] in ("draft", "open_for_registration", "in_progress")
                and existing["funding_status"] != "rejected"
            ):
                raise AppError(
                    code="REPORT_CONFLICT",
                    message="An active or proposed cleanup project already exists for this cluster.",
                    status_code=409,
                )

        overlap_required = any(
            existing["cluster_id"] != cluster_id
            and existing["project_status"] in ("draft", "open_for_registration", "in_progress")
            and existing["funding_status"] != "rejected"
            and haversine_distance_metres(
                cluster["public_lat"],
                cluster["public_lng"],
                existing["public_lat"],
                existing["public_lng"],
            )
            <= settings.CLUSTER_RADIUS_METRES
            for existing in self.projects.values()
        )

        pid = uuid4()
        project = {
            "id": pid,
            "cluster_id": cluster_id,
            "ngo_id": ngo_id,
            "created_by": user_id,
            "title": title,
            "public_lat": cluster["public_lat"],
            "public_lng": cluster["public_lng"],
            "scheduled_start": scheduled_start,
            "scheduled_end": scheduled_end,
            "safety_requirements": safety_requirements,
            "participant_roles": participant_roles,
            "budget_inr": budget_inr,
            "funding_status": "proposed",
            "project_status": "draft",
            "overlap_review_required": overlap_required,
            "created_at": datetime.now(timezone.utc),
        }
        self.projects[pid] = project
        cluster["remediation_status"] = "cleanup_proposed"
        return self._project_dto(project, user_id)

    async def approve_cleanup_funding(
        self, *, project_id: UUID, approver_user_id: UUID
    ) -> dict[str, Any]:
        if not (self.user_roles.get(approver_user_id, set()) & {"reviewer", "admin"}):
            raise AppError(
                code="FORBIDDEN",
                message="Reviewer or admin role required to approve cleanup funding.",
                status_code=403,
            )
        project = self.projects.get(project_id)
        if project is None:
            raise AppError(
                code="RESOURCE_NOT_FOUND", message="Cleanup project not found.", status_code=404
            )
        if project["created_by"] == approver_user_id:
            raise AppError(
                code="FORBIDDEN",
                message="Project creator cannot approve their own cleanup funding.",
                status_code=403,
            )
        if (project["ngo_id"], approver_user_id) in self.ngo_members:
            raise AppError(
                code="FORBIDDEN",
                message="NGO members cannot approve funding for their own NGO cleanup project.",
                status_code=403,
            )
        if project["overlap_review_required"]:
            raise AppError(
                code="REPORT_CONFLICT",
                message="Nearby cleanup overlap review must be resolved before funding approval.",
                status_code=409,
            )
        project["funding_status"] = "funded"
        project["project_status"] = "open_for_registration"
        cluster = self.clusters[project["cluster_id"]]
        cluster["remediation_status"] = "funded"
        cluster["status"] = "ngo_approved"
        return self._project_dto(project, approver_user_id)

    async def apply_for_cleanup(
        self,
        *,
        project_id: UUID,
        user_id: UUID,
        role_name: str,
        participation_type: str,
    ) -> dict[str, Any]:
        project = self.projects.get(project_id)
        if project is None:
            raise AppError(
                code="RESOURCE_NOT_FOUND", message="Cleanup project not found.", status_code=404
            )
        if project["project_status"] != "open_for_registration":
            raise AppError(
                code="REPORT_CONFLICT",
                message="Cleanup project is not open for registration.",
                status_code=409,
            )
        is_original = self._is_original_reporter(project["cluster_id"], user_id)
        if is_original and participation_type == "paid":
            raise AppError(
                status_code=403,
                code="FORBIDDEN",
                message=(
                    "Original reporters cannot receive paid compensation for their own "
                    "reported incident; unpaid volunteer participation is allowed."
                ),
            )
        app_id = uuid4()
        record = {
            "id": app_id,
            "project_id": project_id,
            "user_id": user_id,
            "role_name": role_name,
            "participation_type": participation_type,
            "status": "applied",
            "is_original_reporter": is_original,
            "created_at": datetime.now(timezone.utc),
        }
        self.applications[app_id] = record
        return record

    async def decide_cleanup_application(
        self,
        *,
        project_id: UUID,
        app_id: UUID,
        actor_user_id: UUID,
        status: str,
    ) -> dict[str, Any]:
        project = self.projects.get(project_id)
        if project is None:
            raise AppError(
                code="RESOURCE_NOT_FOUND", message="Cleanup project not found.", status_code=404
            )
        if (project["ngo_id"], actor_user_id) not in self.ngo_members:
            raise AppError(
                code="FORBIDDEN",
                message="Approved NGO membership is required for this action.",
                status_code=403,
            )
        app_row = self.applications.get(app_id)
        if app_row is None or app_row["project_id"] != project_id:
            raise AppError(
                code="RESOURCE_NOT_FOUND",
                message="Cleanup application not found.",
                status_code=404,
            )
        app_row["status"] = status
        return app_row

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
        project = self.projects.get(project_id)
        if project is None:
            raise AppError(
                code="RESOURCE_NOT_FOUND", message="Cleanup project not found.", status_code=404
            )
        if (project["ngo_id"], actor_user_id) not in self.ngo_members:
            raise AppError(
                code="FORBIDDEN",
                message="Approved NGO membership is required for this action.",
                status_code=403,
            )
        app_row = self.applications.get(application_id)
        if app_row is None or app_row["project_id"] != project_id:
            raise AppError(
                code="RESOURCE_NOT_FOUND",
                message="Cleanup application not found.",
                status_code=404,
            )
        if app_row["participation_type"] == "volunteer_unpaid":
            compensation_status = "not_applicable"
            payout_amount_inr = 0.0

        rec = {
            "id": uuid4(),
            "application_id": application_id,
            "project_id": project_id,
            "user_id": app_row["user_id"],
            "verified_hours": verified_hours,
            "training_completed": training_completed,
            "certificate_issued": certificate_issued,
            "verified_by_supervisor_id": actor_user_id,
            "compensation_status": compensation_status,
            "payout_amount_inr": payout_amount_inr,
            "payout_reference": payout_reference,
            "created_at": datetime.now(timezone.utc),
        }
        self.attendance[application_id] = rec
        return rec

    async def complete_cleanup_project(
        self,
        *,
        project_id: UUID,
        actor_user_id: UUID,
        completion_notes: str,
        waste_handover_summary: str,
        after_media_storage_path: str | None,
    ) -> dict[str, Any]:
        project = self.projects.get(project_id)
        if project is None:
            raise AppError(
                code="RESOURCE_NOT_FOUND", message="Cleanup project not found.", status_code=404
            )
        if (project["ngo_id"], actor_user_id) not in self.ngo_members:
            raise AppError(
                code="FORBIDDEN",
                message="Approved NGO membership is required for this action.",
                status_code=403,
            )
        if project["project_status"] in ("completed", "cancelled"):
            raise AppError(
                code="REPORT_CONFLICT",
                message="Cleanup project is already completed or cancelled.",
                status_code=409,
            )
        project["project_status"] = "completed"
        cluster = self.clusters[project["cluster_id"]]
        cluster["status"] = "reassessment_needed"
        cluster["remediation_status"] = "completed_pending_reassessment"
        cluster["requires_reassessment"] = True
        self.completions[project_id] = {
            "project_id": project_id,
            "cluster_id": project["cluster_id"],
            "completion_notes": completion_notes,
            "waste_handover_summary": waste_handover_summary,
            "after_media_storage_path": after_media_storage_path,
            "reassessment_status": "pending_fresh_evidence",
            "verified_by": actor_user_id,
        }
        return {
            "project_id": project_id,
            "cluster_id": project["cluster_id"],
            "project_status": "completed",
            "remediation_status": "completed_pending_reassessment",
            "requires_reassessment": True,
        }


def _make_client(repo: FakeCleanupRepo) -> TestClient:
    settings = Settings(
        SUPABASE_JWT_ALGORITHM="HS256",
        SUPABASE_JWT_SECRET=_TEST_JWT_SECRET,
        PUBLIC_LOCATION_GRID_METRES=200,
        CLUSTER_RADIUS_METRES=100,
    )
    app = create_app(settings=settings)
    app.state.report_repository = repo
    return TestClient(app)


def test_report_verification_routing_and_authorization() -> None:
    repo = FakeCleanupRepo()
    citizen_id = uuid4()
    ngo_staff_id = uuid4()
    ngo_id = uuid4()
    cluster_id = uuid4()
    report_id = uuid4()

    repo.ngo_partners[ngo_id] = {"id": ngo_id, "name": "CleanCoast NGO", "verification_status": "approved"}
    repo.ngo_members[(ngo_id, ngo_staff_id)] = "coordinator"
    repo.clusters[cluster_id] = {
        "id": cluster_id,
        "status": "active",
        "remediation_status": "open",
        "public_lat": 19.08,
        "public_lng": 72.88,
    }
    repo.reports[report_id] = {
        "id": report_id,
        "user_id": citizen_id,
        "status": "pending_human_review",
        "target_cluster_id": cluster_id,
    }

    client = _make_client(repo)

    denied = client.post(
        f"/api/v1/reports/{report_id}/verify",
        json={"decision": "verified"},
        headers={"Authorization": f"Bearer {_make_jwt(citizen_id)}"},
    )
    assert denied.status_code == 403
    assert denied.json()["error"]["code"] == "FORBIDDEN"

    needs_info = client.post(
        f"/api/v1/reports/{report_id}/verify",
        json={"decision": "needs_more_info", "inspection_notes": "Need clearer drain photo", "ngo_id": str(ngo_id)},
        headers={"Authorization": f"Bearer {_make_jwt(ngo_staff_id)}"},
    )
    assert needs_info.status_code == 200
    assert needs_info.json()["status"] == "pending_human_review"
    assert needs_info.json()["cluster_id"] is None

    verified = client.post(
        f"/api/v1/reports/{report_id}/verify",
        json={"decision": "verified", "inspection_notes": "Confirmed roadside dumping", "ngo_id": str(ngo_id)},
        headers={"Authorization": f"Bearer {_make_jwt(ngo_staff_id)}"},
    )
    assert verified.status_code == 200
    assert verified.json()["status"] == "verified"
    assert verified.json()["cluster_id"] == str(cluster_id)
    assert report_id in repo.cluster_reports[cluster_id]


def test_cleanup_proposal_overlap_flag_and_independent_funding_approval() -> None:
    repo = FakeCleanupRepo()
    ngo_id = uuid4()
    coordinator_id = uuid4()
    same_ngo_reviewer_id = uuid4()
    independent_reviewer_id = uuid4()

    repo.ngo_partners[ngo_id] = {"id": ngo_id, "name": "GreenWardens", "verification_status": "approved"}
    repo.ngo_members[(ngo_id, coordinator_id)] = "coordinator"
    repo.ngo_members[(ngo_id, same_ngo_reviewer_id)] = "supervisor"
    repo.user_roles[same_ngo_reviewer_id] = {"reviewer"}
    repo.user_roles[independent_reviewer_id] = {"reviewer"}

    lat1, lng1 = generalize_coordinates(19.0760, 72.8777, 200)
    cluster_1 = uuid4()
    cluster_2 = uuid4()
    repo.clusters[cluster_1] = {
        "id": cluster_1,
        "status": "active",
        "remediation_status": "open",
        "public_lat": lat1,
        "public_lng": lng1,
    }
    repo.clusters[cluster_2] = {
        "id": cluster_2,
        "status": "active",
        "remediation_status": "open",
        "public_lat": lat1,
        "public_lng": lng1,
    }

    client = _make_client(repo)
    start = datetime.now(timezone.utc) + timedelta(days=1)
    end = start + timedelta(hours=4)

    created = client.post(
        "/api/v1/cleanups",
        json={
            "cluster_id": str(cluster_1),
            "ngo_id": str(ngo_id),
            "title": "Drainage Cleanup Drive",
            "scheduled_start": start.isoformat(),
            "scheduled_end": end.isoformat(),
            "safety_requirements": "Gloves, boots, high-vis vests",
            "participant_roles": [{"role_name": "Waste Collector", "slots": 5}],
            "budget_inr": 5000.0,
        },
        headers={"Authorization": f"Bearer {_make_jwt(coordinator_id)}"},
    )
    assert created.status_code == 201
    p1 = created.json()
    assert p1["overlap_review_required"] is False
    assert p1["remediation_status"] == "cleanup_proposed"

    # Duplicate active cleanup on same cluster -> 409
    dup = client.post(
        "/api/v1/cleanups",
        json={
            "cluster_id": str(cluster_1),
            "ngo_id": str(ngo_id),
            "title": "Duplicate Drive",
            "scheduled_start": start.isoformat(),
            "scheduled_end": end.isoformat(),
            "safety_requirements": "Gloves",
            "participant_roles": [],
            "budget_inr": 1000.0,
        },
        headers={"Authorization": f"Bearer {_make_jwt(coordinator_id)}"},
    )
    assert dup.status_code == 409

    # Nearby cluster within CLUSTER_RADIUS_METRES -> flagged overlap_review_required=True
    nearby = client.post(
        "/api/v1/cleanups",
        json={
            "cluster_id": str(cluster_2),
            "ngo_id": str(ngo_id),
            "title": "Nearby Cluster Drive",
            "scheduled_start": start.isoformat(),
            "scheduled_end": end.isoformat(),
            "safety_requirements": "Gloves",
            "participant_roles": [],
            "budget_inr": 2500.0,
        },
        headers={"Authorization": f"Bearer {_make_jwt(coordinator_id)}"},
    )
    assert nearby.status_code == 201
    p2 = nearby.json()
    assert p2["overlap_review_required"] is True

    # Same-NGO reviewer collusion -> 403 FORBIDDEN
    collusion = client.post(
        f"/api/v1/cleanups/{p1['id']}/approve-funding",
        headers={"Authorization": f"Bearer {_make_jwt(same_ngo_reviewer_id)}"},
    )
    assert collusion.status_code == 403

    # Overlap-flagged project cannot be funded -> 409 REPORT_CONFLICT
    overlap_block = client.post(
        f"/api/v1/cleanups/{p2['id']}/approve-funding",
        headers={"Authorization": f"Bearer {_make_jwt(independent_reviewer_id)}"},
    )
    assert overlap_block.status_code == 409

    # Independent reviewer approves non-overlapping project -> 200 OK
    approved = client.post(
        f"/api/v1/cleanups/{p1['id']}/approve-funding",
        headers={"Authorization": f"Bearer {_make_jwt(independent_reviewer_id)}"},
    )
    assert approved.status_code == 200
    assert approved.json()["funding_status"] == "funded"
    assert approved.json()["project_status"] == "open_for_registration"
    assert approved.json()["remediation_status"] == "funded"


def test_original_reporter_paid_block_unpaid_allowed_attendance_and_completion() -> None:
    repo = FakeCleanupRepo()
    ngo_id = uuid4()
    coordinator_id = uuid4()
    reviewer_id = uuid4()
    reporter_a = uuid4()
    reporter_b = uuid4()
    other_user_c = uuid4()

    repo.ngo_partners[ngo_id] = {"id": ngo_id, "name": "RiverCare", "verification_status": "approved"}
    repo.ngo_members[(ngo_id, coordinator_id)] = "supervisor"
    repo.user_roles[reviewer_id] = {"reviewer"}

    cluster_1 = uuid4()
    cluster_other = uuid4()
    repo.clusters[cluster_1] = {
        "id": cluster_1,
        "status": "active",
        "remediation_status": "open",
        "requires_reassessment": False,
        "public_lat": 19.08,
        "public_lng": 72.88,
    }
    repo.clusters[cluster_other] = {
        "id": cluster_other,
        "status": "active",
        "remediation_status": "open",
        "requires_reassessment": False,
        "public_lat": 19.20,
        "public_lng": 72.95,
    }
    repo.risk_assessments[cluster_1] = {"priority": "high", "is_current": True}

    r_a = uuid4()
    r_b = uuid4()
    r_c_other = uuid4()
    repo.reports[r_a] = {"id": r_a, "user_id": reporter_a, "status": "submitted"}
    repo.reports[r_b] = {"id": r_b, "user_id": reporter_b, "status": "submitted"}
    repo.reports[r_c_other] = {"id": r_c_other, "user_id": other_user_c, "status": "submitted"}
    repo.cluster_reports[cluster_1] = {r_a, r_b}
    repo.cluster_reports[cluster_other] = {r_c_other}

    client = _make_client(repo)
    start = datetime.now(timezone.utc) + timedelta(days=1)
    end = start + timedelta(hours=3)

    created = client.post(
        "/api/v1/cleanups",
        json={
            "cluster_id": str(cluster_1),
            "ngo_id": str(ngo_id),
            "title": "Canal Cleanup",
            "scheduled_start": start.isoformat(),
            "scheduled_end": end.isoformat(),
            "safety_requirements": "PPE required",
            "participant_roles": [{"role_name": "Crew", "slots": 4}],
            "budget_inr": 4000.0,
        },
        headers={"Authorization": f"Bearer {_make_jwt(coordinator_id)}"},
    )
    project_id = created.json()["id"]

    client.post(
        f"/api/v1/cleanups/{project_id}/approve-funding",
        headers={"Authorization": f"Bearer {_make_jwt(reviewer_id)}"},
    )

    # Listing & detail reflect user_is_original_reporter accurately
    listing = client.get(
        "/api/v1/cleanups",
        headers={"Authorization": f"Bearer {_make_jwt(reporter_b)}"},
    )
    assert listing.status_code == 200
    assert listing.json()["data"][0]["user_is_original_reporter"] is True

    # Both original reporters on cluster_1 are blocked from paid roles -> 403
    for uid in (reporter_a, reporter_b):
        paid_attempt = client.post(
            f"/api/v1/cleanups/{project_id}/apply",
            json={"role_name": "Crew", "participation_type": "paid"},
            headers={"Authorization": f"Bearer {_make_jwt(uid)}"},
        )
        assert paid_attempt.status_code == 403
        assert paid_attempt.json()["error"]["code"] == "FORBIDDEN"

    # Original reporter CAN join as volunteer_unpaid -> 201
    unpaid_app = client.post(
        f"/api/v1/cleanups/{project_id}/apply",
        json={"role_name": "Crew", "participation_type": "volunteer_unpaid"},
        headers={"Authorization": f"Bearer {_make_jwt(reporter_a)}"},
    )
    assert unpaid_app.status_code == 201
    assert unpaid_app.json()["is_original_reporter"] is True
    assert unpaid_app.json()["participation_type"] == "volunteer_unpaid"

    # User who reported a DIFFERENT cluster IS eligible for paid participation on cluster_1 -> 201
    paid_app = client.post(
        f"/api/v1/cleanups/{project_id}/apply",
        json={"role_name": "Crew", "participation_type": "paid"},
        headers={"Authorization": f"Bearer {_make_jwt(other_user_c)}"},
    )
    assert paid_app.status_code == 201
    assert paid_app.json()["is_original_reporter"] is False

    # NGO selects paid participant
    selected = client.patch(
        f"/api/v1/cleanups/{project_id}/applications/{paid_app.json()['id']}",
        json={"status": "selected"},
        headers={"Authorization": f"Bearer {_make_jwt(coordinator_id)}"},
    )
    assert selected.status_code == 200
    assert selected.json()["status"] == "selected"

    # Attendance for paid participant records payout
    paid_att = client.post(
        f"/api/v1/cleanups/{project_id}/attendance",
        json={
            "application_id": paid_app.json()["id"],
            "verified_hours": 3.5,
            "training_completed": True,
            "certificate_issued": True,
            "compensation_status": "pending_payout",
            "payout_amount_inr": 600.0,
            "payout_reference": "UPI-REF-1",
        },
        headers={"Authorization": f"Bearer {_make_jwt(coordinator_id)}"},
    )
    assert paid_att.status_code == 201
    assert paid_att.json()["compensation_status"] == "pending_payout"
    assert paid_att.json()["payout_amount_inr"] == 600.0

    # Attendance for volunteer_unpaid forces not_applicable and 0.0 payout
    unpaid_att = client.post(
        f"/api/v1/cleanups/{project_id}/attendance",
        json={
            "application_id": unpaid_app.json()["id"],
            "verified_hours": 3.0,
            "training_completed": True,
            "certificate_issued": True,
            "compensation_status": "pending_payout",
            "payout_amount_inr": 500.0,
        },
        headers={"Authorization": f"Bearer {_make_jwt(coordinator_id)}"},
    )
    assert unpaid_att.status_code == 201
    assert unpaid_att.json()["compensation_status"] == "not_applicable"
    assert unpaid_att.json()["payout_amount_inr"] == 0.0

    # Completion transitions cluster to reassessment_needed without downgrading risk
    completed = client.post(
        f"/api/v1/cleanups/{project_id}/complete",
        json={
            "completion_notes": "Cleared 180kg of plastic and silt.",
            "waste_handover_summary": "Handed over to municipal MRF facility.",
            "after_media_storage_path": f"cleanups/{project_id}/after.jpg",
        },
        headers={"Authorization": f"Bearer {_make_jwt(coordinator_id)}"},
    )
    assert completed.status_code == 200
    assert completed.json()["project_status"] == "completed"
    assert completed.json()["remediation_status"] == "completed_pending_reassessment"
    assert completed.json()["requires_reassessment"] is True
    assert repo.clusters[cluster_1]["status"] == "reassessment_needed"
    assert repo.risk_assessments[cluster_1]["priority"] == "high"
