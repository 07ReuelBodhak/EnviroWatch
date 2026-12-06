"""API integration tests for map features, hotspot details, and alerts under /api/v1."""

from datetime import datetime, timedelta, timezone
from typing import Any
from uuid import UUID, uuid4

from fastapi.testclient import TestClient
import jwt

from app.core.config import Settings
from app.main import create_app


def _make_jwt(user_id: UUID, secret: str) -> str:
    now = datetime.now(timezone.utc)
    payload = {
        "sub": str(user_id),
        "aud": "authenticated",
        "exp": int((now + timedelta(minutes=10)).timestamp()),
    }
    return jwt.encode(payload, secret, algorithm="HS256")


class FakeMapAlertRepo:
    def __init__(self, hotspot_id: UUID, alert_id: UUID, owner_id: UUID) -> None:
        self.hotspot_id = hotspot_id
        self.alert_id = alert_id
        self.owner_id = owner_id
        self.alert_read = False
        self.preferences: dict[UUID, dict[str, Any]] = {}

    async def get_map_features(self, **kwargs: Any) -> tuple[list[dict[str, Any]], list[dict[str, Any]]]:
        now = datetime.now(timezone.utc)
        hotspots = [
            {
                "id": self.hotspot_id,
                "primary_category": "stagnant_water",
                "extent_radius_m": 85,
                "report_count": 3,
                "updated_at": now,
                "priority": "moderate",
                "evidence_json": {"categories": ["stagnant_water"]},
                "public_lat": 19.08,
                "public_lng": 72.88,
                "remediation_status": "cleanup_proposed",
                "requires_reassessment": True,
                "active_cleanup_project_id": uuid4(),
            }
        ]
        reports = [
            {
                "id": uuid4(),
                "category": "stagnant_water",
                "status": "submitted",
                "observed_at": now,
                "public_lat": 19.08,
                "public_lng": 72.88,
            }
        ]
        return hotspots, reports

    async def get_hotspot_detail(self, *, hotspot_id: UUID) -> dict[str, Any] | None:
        if hotspot_id != self.hotspot_id:
            return None
        now = datetime.now(timezone.utc)
        return {
            "id": self.hotspot_id,
            "status": "active",
            "primary_category": "stagnant_water",
            "extent_radius_m": 85,
            "report_count": 3,
            "distinct_user_count": 2,
            "started_at": now - timedelta(hours=2),
            "last_observed_at": now,
            "public_lat": 19.08,
            "public_lng": 72.88,
            "priority": "moderate",
            "rationale": "Assigned moderate environmental risk priority.",
            "limitations": ["Community-reported visual observations only; not a medical diagnosis."],
            "report_ids": [uuid4(), uuid4(), uuid4()],
            "remediation_status": "cleanup_proposed",
            "requires_reassessment": True,
            "active_cleanup_project_id": uuid4(),
        }

    async def list_user_alerts(self, *, user_id: UUID, limit: int = 50) -> list[dict[str, Any]]:
        if user_id != self.owner_id:
            return []
        return [
            {
                "id": self.alert_id,
                "cluster_id": self.hotspot_id,
                "assessment_id": uuid4(),
                "title": "Potential environmental concern nearby (stagnant water)",
                "body": "Informational alert only; not a confirmed health or medical finding.",
                "status": "read" if self.alert_read else "unread",
                "created_at": datetime.now(timezone.utc),
                "read_at": datetime.now(timezone.utc) if self.alert_read else None,
            }
        ]

    async def mark_alert_read(self, *, alert_id: UUID, user_id: UUID) -> dict[str, Any] | None:
        if alert_id != self.alert_id or user_id != self.owner_id:
            return None
        self.alert_read = True
        return {
            "id": self.alert_id,
            "cluster_id": self.hotspot_id,
            "assessment_id": uuid4(),
            "title": "Potential environmental concern nearby (stagnant water)",
            "body": "Informational alert only; not a confirmed health or medical finding.",
            "status": "read",
            "created_at": datetime.now(timezone.utc),
            "read_at": datetime.now(timezone.utc),
        }

    async def get_alert_preferences(self, user_id: UUID) -> dict[str, Any] | None:
        return self.preferences.get(user_id)

    async def upsert_alert_preferences(self, **kwargs: Any) -> dict[str, Any]:
        record = {
            "user_id": kwargs["user_id"],
            "alerts_enabled": kwargs["alerts_enabled"],
            "radius_m": kwargs["radius_m"],
            "categories": kwargs["categories"],
            "updated_at": datetime.now(timezone.utc),
            "approx_lat": 19.08 if kwargs["home_latitude"] is not None else None,
            "approx_lng": 72.88 if kwargs["home_longitude"] is not None else None,
        }
        self.preferences[kwargs["user_id"]] = record
        return record


def _build_client() -> tuple[TestClient, UUID, UUID, UUID, str]:
    secret = "test-hs256-secret-key-at-least-32-bytes"
    owner_id = uuid4()
    hotspot_id = uuid4()
    alert_id = uuid4()
    settings = Settings(
        SUPABASE_JWT_ALGORITHM="HS256",
        SUPABASE_JWT_SECRET=secret,
        MAX_MAP_SPAN_DEGREES=5.0,
    )
    app = create_app(settings=settings)
    app.state.report_repository = FakeMapAlertRepo(hotspot_id, alert_id, owner_id)
    return TestClient(app), owner_id, hotspot_id, alert_id, secret


def test_map_features_bounds_and_hotspot_detail() -> None:
    client, owner_id, hotspot_id, _, secret = _build_client()
    token = _make_jwt(owner_id, secret)

    # Exceeds MAX_MAP_SPAN_DEGREES=5.0
    bad_span = client.get(
        "/api/v1/map/features?min_lat=10.0&min_lng=70.0&max_lat=20.0&max_lng=72.0",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert bad_span.status_code == 422
    assert bad_span.json()["error"]["code"] == "VALIDATION_ERROR"

    # Valid bounded viewport
    res = client.get(
        "/api/v1/map/features?min_lat=19.0&min_lng=72.0&max_lat=20.0&max_lng=73.0&categories=stagnant_water",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert res.status_code == 200
    data = res.json()["data"]
    assert len(data) == 2
    assert {item["feature_type"] for item in data} == {"hotspot", "report"}
    assert all("location_exact" not in item for item in data)
    hotspot_item = next(item for item in data if item["feature_type"] == "hotspot")
    assert hotspot_item["remediation_status"] == "cleanup_proposed"
    assert hotspot_item["requires_reassessment"] is True
    assert hotspot_item["active_cleanup_project_id"] is not None

    hs_res = client.get(
        f"/api/v1/hotspots/{hotspot_id}",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert hs_res.status_code == 200
    assert hs_res.json()["priority"] == "moderate"
    assert len(hs_res.json()["report_ids"]) == 3
    assert hs_res.json()["remediation_status"] == "cleanup_proposed"
    assert hs_res.json()["requires_reassessment"] is True
    assert hs_res.json()["active_cleanup_project_id"] is not None

    missing_hs = client.get(
        f"/api/v1/hotspots/{uuid4()}",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert missing_hs.status_code == 404


def test_alerts_inbox_read_ownership_and_preferences() -> None:
    client, owner_id, _, alert_id, secret = _build_client()
    owner_token = _make_jwt(owner_id, secret)
    other_token = _make_jwt(uuid4(), secret)

    inbox = client.get("/api/v1/alerts", headers={"Authorization": f"Bearer {owner_token}"})
    assert inbox.status_code == 200
    assert inbox.json()["data"][0]["status"] == "unread"

    # Non-owner receives 404
    other_read = client.patch(
        f"/api/v1/alerts/{alert_id}/read",
        headers={"Authorization": f"Bearer {other_token}"},
    )
    assert other_read.status_code == 404

    owner_read = client.patch(
        f"/api/v1/alerts/{alert_id}/read",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert owner_read.status_code == 200
    assert owner_read.json()["status"] == "read"

    default_prefs = client.get(
        "/api/v1/alerts/preferences",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert default_prefs.status_code == 200
    assert default_prefs.json()["user_id"] == str(owner_id)
    assert default_prefs.json()["alerts_enabled"] is False
    assert default_prefs.json()["home_location_approx"] is None
    assert default_prefs.json()["radius_m"] == 2000
    assert default_prefs.json()["categories"] == []

    prefs = client.patch(
        "/api/v1/alerts/preferences",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={
            "alerts_enabled": True,
            "home_latitude": 19.076,
            "home_longitude": 72.8777,
            "radius_m": 2000,
            "categories": ["stagnant_water"],
        },
    )
    assert prefs.status_code == 200
    assert prefs.json()["alerts_enabled"] is True
    assert prefs.json()["home_location_approx"] == {"latitude": 19.08, "longitude": 72.88}

    saved_prefs = client.get(
        "/api/v1/alerts/preferences",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert saved_prefs.status_code == 200
    assert saved_prefs.json()["alerts_enabled"] is True
    assert saved_prefs.json()["home_location_approx"] == {"latitude": 19.08, "longitude": 72.88}
    assert saved_prefs.json()["radius_m"] == 2000
    assert saved_prefs.json()["categories"] == ["stagnant_water"]
