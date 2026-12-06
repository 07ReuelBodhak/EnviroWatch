"""API integration tests for profile and report endpoints under /api/v1."""

from datetime import datetime, timedelta, timezone
import io
from typing import Any
from uuid import UUID, uuid4

from fastapi.testclient import TestClient
import jwt
from PIL import Image, ImageDraw
import pytest

from app.ai.image_fingerprint import StoredFingerprint, compute_image_fingerprint
from app.ai.image_sanitizer import sanitize_image_bytes
from app.ai.schemas import AIAnalysisResult, VisualObservation
from app.core.config import Settings
from app.core.errors import AppError
from app.main import create_app


def _make_jwt(user_id: UUID, secret: str) -> str:
    now = datetime.now(timezone.utc)
    payload = {
        "sub": str(user_id),
        "aud": "authenticated",
        "exp": int((now + timedelta(minutes=10)).timestamp()),
    }
    return jwt.encode(payload, secret, algorithm="HS256")


def _make_test_jpeg_bytes(*, color: tuple[int, int, int] = (20, 120, 200)) -> bytes:
    img = Image.new("RGB", (64, 64), color)
    draw = ImageDraw.Draw(img)
    draw.rectangle([8, 8, 52, 52], fill=(250, 200, 30))
    draw.line([0, 0, 63, 63], fill=(10, 10, 10), width=3)
    buf = io.BytesIO()
    img.save(buf, format="JPEG", quality=92)
    return buf.getvalue()


class FakeStorage:
    def __init__(self) -> None:
        self.uploads: list[tuple[str, bytes, str]] = []
        self.signed_calls: list[str] = []

    async def upload_private_image(
        self, storage_path: str, content: bytes, mime_type: str
    ) -> str:
        self.uploads.append((storage_path, content, mime_type))
        return storage_path

    async def create_signed_url(
        self, storage_path: str, expires_in: int | None = None
    ) -> str:
        self.signed_calls.append(storage_path)
        return f"https://signed.example/{storage_path}?ttl={expires_in or 120}"


class FakeRepo:
    def __init__(self) -> None:
        self.profiles: dict[UUID, dict[str, Any]] = {}
        self.recent_count = 0
        self.reservations: set[str] = set()
        self.released: list[str] = []
        self.fingerprints: list[StoredFingerprint] = []
        self.reports: dict[UUID, dict[str, Any]] = {}
        self.finalized_replays: set[tuple[UUID, str]] = set()

    async def get_profile(self, user_id: UUID) -> dict[str, Any] | None:
        return self.profiles.get(user_id)

    async def upsert_profile(
        self, *, user_id: UUID, username: str, display_name: str | None
    ) -> dict[str, Any]:
        record = {
            "user_id": user_id,
            "username": username,
            "display_name": display_name,
            "created_at": datetime.now(timezone.utc),
        }
        self.profiles[user_id] = record
        return record

    async def count_recent_user_analyses(self, *, user_id: UUID, window_hours: int = 1) -> int:
        return self.recent_count

    async def acquire_fingerprint_reservation(
        self, *, fingerprint_key: str, user_id: UUID, ttl_seconds: int
    ) -> bool:
        if fingerprint_key in self.reservations:
            return False
        self.reservations.add(fingerprint_key)
        return True

    async def release_fingerprint_reservation(
        self, *, fingerprint_key: str, user_id: UUID
    ) -> None:
        self.reservations.discard(fingerprint_key)
        self.released.append(fingerprint_key)

    async def fetch_recent_fingerprints(self, *, window_days: int) -> list[StoredFingerprint]:
        return list(self.fingerprints)

    async def create_analyzed_draft(self, **kwargs: Any) -> dict[str, Any]:
        rid = kwargs["report_id"]
        now = datetime.now(timezone.utc)
        self.reports[rid] = {
            "id": rid,
            "user_id": kwargs["user_id"],
            "idempotency_key": kwargs["idempotency_key"],
            "category": kwargs["analysis_payload"]["observations"][0]["category"]
            if kwargs["analysis_payload"].get("observations")
            else "other_uncertain",
            "user_description": None,
            "status": kwargs["status"],
            "location_source": kwargs["location_source"],
            "location_accuracy_m": kwargs["location_accuracy_m"],
            "observed_at": kwargs["observed_at"],
            "created_at": now,
            "updated_at": now,
            "exact_lat": kwargs["latitude"],
            "exact_lng": kwargs["longitude"],
            "public_lat": round(kwargs["latitude"], 2),
            "public_lng": round(kwargs["longitude"], 2),
            "storage_path": kwargs["storage_path"],
            "classification_status": kwargs["classification_status"],
            "result_json": kwargs["analysis_payload"],
        }
        return {"report_id": rid, "status": kwargs["status"]}

    async def get_report_detail(self, *, report_id: UUID) -> dict[str, Any] | None:
        return self.reports.get(report_id)

    async def update_draft_report(
        self, *, report_id: UUID, user_id: UUID, updates: dict[str, Any], settings: Settings
    ) -> dict[str, Any]:
        row = self.reports.get(report_id)
        if row is None:
            raise AppError(code="RESOURCE_NOT_FOUND", message="Report not found.", status_code=404)
        if row["user_id"] != user_id:
            raise AppError(code="FORBIDDEN", message="Forbidden.", status_code=403)
        if row["status"] not in ("awaiting_user_review", "processing_failed"):
            raise AppError(code="REPORT_CONFLICT", message="Cannot edit submitted report.", status_code=409)
        for key, val in updates.items():
            if key == "latitude":
                row["exact_lat"] = val
            elif key == "longitude":
                row["exact_lng"] = val
            else:
                row[key] = val
        row["updated_at"] = datetime.now(timezone.utc)
        return row

    async def finalize_report(self, **kwargs: Any) -> tuple[dict[str, Any], bool]:
        rid = kwargs["report_id"]
        uid = kwargs["user_id"]
        idem = kwargs["idempotency_key"]
        row = self.reports.get(rid)
        if row is None:
            raise AppError(code="RESOURCE_NOT_FOUND", message="Report not found.", status_code=404)
        if row["user_id"] != uid:
            raise AppError(code="FORBIDDEN", message="Forbidden.", status_code=403)
        is_replay = (uid, idem) in self.finalized_replays
        row["status"] = "submitted"
        row["category"] = kwargs["category"]
        row["user_description"] = kwargs["user_description"]
        self.finalized_replays.add((uid, idem))
        return (
            {
                "id": rid,
                "status": "submitted",
                "category": row["category"],
                "public_location": {"latitude": row["public_lat"], "longitude": row["public_lng"]},
                "observed_at": row["observed_at"],
                "created_at": row["created_at"],
                "cluster_id": uuid4(),
            },
            is_replay,
        )

    async def list_nearby_reports(self, **kwargs: Any) -> list[dict[str, Any]]:
        return [
            {
                "id": r["id"],
                "category": r["category"],
                "status": r["status"],
                "public_lat": r["public_lat"],
                "public_lng": r["public_lng"],
                "observed_at": r["observed_at"],
                "created_at": r["created_at"],
            }
            for r in self.reports.values()
            if r["status"] == "submitted"
        ]


def _build_client(
    *,
    rate_limit: int = 20,
) -> tuple[TestClient, FakeRepo, FakeStorage, str]:
    secret = "test-hs256-secret-key-at-least-32-bytes"
    settings = Settings(
        SUPABASE_JWT_ALGORITHM="HS256",
        SUPABASE_JWT_SECRET=secret,
        ANALYZE_USER_RATE_LIMIT_PER_HOUR=rate_limit,
    )
    app = create_app(settings=settings)
    repo = FakeRepo()
    storage = FakeStorage()
    app.state.report_repository = repo
    app.state.storage_service = storage
    return TestClient(app), repo, storage, secret


def test_profile_and_analyze_success_and_role_based_report_detail(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    client, repo, storage, secret = _build_client()
    owner_id = uuid4()
    other_id = uuid4()
    owner_token = _make_jwt(owner_id, secret)
    other_token = _make_jwt(other_id, secret)

    prof_res = client.put(
        "/api/v1/profile",
        headers={"Authorization": f"Bearer {owner_token}"},
        json={"username": "citizen_one", "display_name": "Citizen One"},
    )
    assert prof_res.status_code == 200
    assert prof_res.json()["username"] == "citizen_one"

    vision_calls = 0

    async def fake_vision(*args: Any, **kwargs: Any) -> dict[str, Any]:
        nonlocal vision_calls
        vision_calls += 1
        return {
            "status": "completed",
            "analysis": AIAnalysisResult(
                classification_status="classified",
                observations=[
                    VisualObservation(
                        category="stagnant_water",
                        description="Standing water near drain",
                        visual_evidence=["pooled water"],
                        uncertainty="Cannot confirm pathogen presence",
                    )
                ],
                limitations=["Visual inspection only; cannot confirm disease."],
            ),
        }

    monkeypatch.setattr("app.api.v1.reports.run_vision_analysis", fake_vision)

    jpeg_bytes = _make_test_jpeg_bytes()
    analyze_res = client.post(
        "/api/v1/reports/analyze",
        headers={"Authorization": f"Bearer {owner_token}"},
        files={"image": ("hazard.jpg", jpeg_bytes, "image/jpeg")},
        data={
            "latitude": "19.076",
            "longitude": "72.8777",
            "location_source": "gps",
            "observed_at": "2026-12-06T05:30:00Z",
            "idempotency_key": "idem-1",
        },
    )
    assert analyze_res.status_code == 200
    body = analyze_res.json()
    assert body["status"] == "awaiting_user_review"
    assert vision_calls == 1
    assert len(storage.uploads) == 1
    assert len(repo.released) == 1
    report_id = body["report_id"]

    # Owner gets location_exact + signed_image_url, never storage_path
    owner_detail = client.get(
        f"/api/v1/reports/{report_id}",
        headers={"Authorization": f"Bearer {owner_token}"},
    )
    assert owner_detail.status_code == 200
    owner_json = owner_detail.json()
    assert "location_exact" in owner_json
    assert owner_json["signed_image_url"].startswith("https://signed.example/")
    assert "storage_path" not in owner_json

    # Non-owner gets PublicReportDetail (no location_exact, no storage_path)
    public_detail = client.get(
        f"/api/v1/reports/{report_id}",
        headers={"Authorization": f"Bearer {other_token}"},
    )
    assert public_detail.status_code == 200
    public_json = public_detail.json()
    assert "location_exact" not in public_json
    assert "location_source" not in public_json
    assert "storage_path" not in public_json
    assert "public_location" in public_json


def test_analyze_duplicate_and_rate_limit_skip_groq_and_storage(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    client, repo, storage, secret = _build_client(rate_limit=5)
    user_id = uuid4()
    token = _make_jwt(user_id, secret)

    jpeg_bytes = _make_test_jpeg_bytes()
    sanitized = sanitize_image_bytes(jpeg_bytes)
    fp = compute_image_fingerprint(sanitized.image_rgb, sanitized.original_sha256)
    existing_id = str(uuid4())
    repo.fingerprints.append(
        StoredFingerprint(
            report_id=existing_id,
            original_sha256=fp.original_sha256,
            canonical_pixel_sha256=fp.canonical_pixel_sha256,
            phash=fp.phash,
            crop_resistant_hash=fp.crop_resistant_hash,
            latitude_exact=19.076,
            longitude_exact=72.8777,
            public_latitude=19.08,
            public_longitude=72.88,
        )
    )

    async def fail_if_called(*args: Any, **kwargs: Any) -> dict[str, Any]:
        raise AssertionError("Groq should not be called for duplicate images")

    monkeypatch.setattr("app.api.v1.reports.run_vision_analysis", fail_if_called)

    dup_res = client.post(
        "/api/v1/reports/analyze",
        headers={"Authorization": f"Bearer {token}"},
        files={"image": ("hazard.jpg", jpeg_bytes, "image/jpeg")},
        data={
            "latitude": "19.0761",
            "longitude": "72.8778",
            "location_source": "gps",
            "observed_at": "2026-12-06T05:30:00Z",
            "idempotency_key": "idem-dup",
        },
    )
    assert dup_res.status_code == 409
    err = dup_res.json()["error"]
    assert err["code"] == "DUPLICATE_REPORT"
    assert err["details"]["matched_report_id"] == existing_id
    assert "location_exact" not in err["details"]
    assert len(storage.uploads) == 0
    assert len(repo.released) == 1

    # Rate limit exceeded
    repo.recent_count = 5
    rl_res = client.post(
        "/api/v1/reports/analyze",
        headers={"Authorization": f"Bearer {token}"},
        files={"image": ("hazard.jpg", jpeg_bytes, "image/jpeg")},
        data={
            "latitude": "19.076",
            "longitude": "72.8777",
            "location_source": "gps",
            "observed_at": "2026-12-06T05:30:00Z",
            "idempotency_key": "idem-rl",
        },
    )
    assert rl_res.status_code == 429
    assert rl_res.json()["error"]["code"] == "RATE_LIMITED"


def test_analyze_quota_exhausted_returns_429_with_retry_after(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    client, _, _, secret = _build_client()
    token = _make_jwt(uuid4(), secret)

    async def quota_vision(*args: Any, **kwargs: Any) -> dict[str, Any]:
        return {
            "status": "ai_quota_exhausted",
            "error_code": "AI_QUOTA_EXHAUSTED",
            "retry_after_seconds": 12.2,
        }

    monkeypatch.setattr("app.api.v1.reports.run_vision_analysis", quota_vision)

    res = client.post(
        "/api/v1/reports/analyze",
        headers={"Authorization": f"Bearer {token}"},
        files={"image": ("hazard.jpg", _make_test_jpeg_bytes(), "image/jpeg")},
        data={
            "latitude": "19.076",
            "longitude": "72.8777",
            "location_source": "gps",
            "observed_at": "2026-12-06T05:30:00Z",
            "idempotency_key": "idem-quota",
        },
    )
    assert res.status_code == 429
    assert res.headers["retry-after"] == "13"
    assert res.json()["error"]["code"] == "AI_QUOTA_EXHAUSTED"


def test_finalize_idempotent_replay_patch_conflict_and_nearby(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    client, _, _, secret = _build_client()
    user_id = uuid4()
    token = _make_jwt(user_id, secret)

    async def fake_vision(*args: Any, **kwargs: Any) -> dict[str, Any]:
        return {
            "status": "completed",
            "analysis": AIAnalysisResult(
                classification_status="classified",
                observations=[
                    VisualObservation(
                        category="garbage_accumulation",
                        description="Garbage pile",
                        visual_evidence=["plastic waste"],
                        uncertainty="Cannot confirm duration",
                    )
                ],
                limitations=["Visual inspection only."],
            ),
        }

    monkeypatch.setattr("app.api.v1.reports.run_vision_analysis", fake_vision)
    analyze_res = client.post(
        "/api/v1/reports/analyze",
        headers={"Authorization": f"Bearer {token}"},
        files={"image": ("hazard.jpg", _make_test_jpeg_bytes(), "image/jpeg")},
        data={
            "latitude": "19.076",
            "longitude": "72.8777",
            "location_source": "gps",
            "observed_at": "2026-12-06T05:30:00Z",
            "idempotency_key": "idem-fin",
        },
    )
    report_id = analyze_res.json()["report_id"]

    patch_res = client.patch(
        f"/api/v1/reports/{report_id}",
        headers={"Authorization": f"Bearer {token}"},
        json={"user_description": "Updated draft note"},
    )
    assert patch_res.status_code == 200
    assert patch_res.json()["user_description"] == "Updated draft note"

    payload = {
        "report_id": report_id,
        "idempotency_key": "idem-fin",
        "category": "garbage_accumulation",
        "user_description": "Confirmed garbage pile",
        "latitude": 19.076,
        "longitude": 72.8777,
        "location_source": "gps",
        "observed_at": "2026-12-06T05:30:00Z",
    }
    first = client.post("/api/v1/reports", headers={"Authorization": f"Bearer {token}"}, json=payload)
    assert first.status_code == 201

    replay = client.post("/api/v1/reports", headers={"Authorization": f"Bearer {token}"}, json=payload)
    assert replay.status_code == 200

    patch_after = client.patch(
        f"/api/v1/reports/{report_id}",
        headers={"Authorization": f"Bearer {token}"},
        json={"user_description": "Late edit"},
    )
    assert patch_after.status_code == 409
    assert patch_after.json()["error"]["code"] == "REPORT_CONFLICT"

    nearby = client.get(
        "/api/v1/reports/nearby?min_lat=19.0&min_lng=72.0&max_lat=20.0&max_lng=73.0",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert nearby.status_code == 200
    assert len(nearby.json()["data"]) == 1
    assert "location_exact" not in nearby.json()["data"][0]


def test_get_profile_returns_existing_404_when_absent_and_401_without_jwt() -> None:
    client, _, _, secret = _build_client()
    user_id = uuid4()
    token = _make_jwt(user_id, secret)

    unauth_res = client.get("/api/v1/profile")
    assert unauth_res.status_code == 401
    assert unauth_res.json()["error"]["code"] == "AUTH_REQUIRED"

    missing_res = client.get(
        "/api/v1/profile",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert missing_res.status_code == 404
    assert missing_res.json()["error"]["code"] == "RESOURCE_NOT_FOUND"

    put_res = client.put(
        "/api/v1/profile",
        headers={"Authorization": f"Bearer {token}"},
        json={"username": "citizen_two", "display_name": "Citizen Two"},
    )
    assert put_res.status_code == 200

    get_res = client.get(
        "/api/v1/profile",
        headers={"Authorization": f"Bearer {token}"},
    )
    assert get_res.status_code == 200
    body = get_res.json()
    assert body["user_id"] == str(user_id)
    assert body["username"] == "citizen_two"
    assert body["display_name"] == "Citizen Two"
    assert "created_at" in body
