"""Unit tests for health endpoint, config defaults, and error envelope."""

from fastapi.testclient import TestClient
from pydantic import ValidationError
import pytest

from app.core.config import Settings
from app.main import create_app


def test_health_returns_ok_unconfigured_without_credentials() -> None:
    app = create_app(Settings())
    with TestClient(app) as client:
        response = client.get("/api/v1/health")

    assert response.status_code == 200
    assert response.json() == {"status": "ok", "db": "unconfigured"}


def test_settings_reject_non_positive_thresholds() -> None:
    with pytest.raises(ValidationError):
        Settings(CLUSTER_RADIUS_METRES=0)
    with pytest.raises(ValidationError):
        Settings(HOTSPOT_MIN_REPORTS=-1)


def test_validation_error_uses_standard_envelope_without_input_echo() -> None:
    app = create_app(Settings())

    @app.get("/_test/items/{item_id}")
    async def read_item(item_id: int) -> dict[str, int]:
        return {"item_id": item_id}

    with TestClient(app) as client:
        response = client.get("/_test/items/sensitive_secret_input")

    assert response.status_code == 422
    body = response.json()
    assert body["error"]["code"] == "VALIDATION_ERROR"
    assert "sensitive_secret_input" not in response.text
    for err in body["error"]["details"]["errors"]:
        assert "input" not in err


def test_unhandled_exception_returns_static_internal_error() -> None:
    app = create_app(Settings())

    @app.get("/_test/boom")
    async def boom() -> None:
        raise RuntimeError("postgres://user:secret_password@localhost/db")

    with TestClient(app, raise_server_exceptions=False) as client:
        response = client.get("/_test/boom")

    assert response.status_code == 500
    assert response.json() == {
        "error": {
            "code": "INTERNAL_ERROR",
            "message": "An internal error occurred.",
            "details": {},
        }
    }
    assert "secret_password" not in response.text


def test_cors_preflight_allows_localhost_origin() -> None:
    app = create_app(Settings())
    with TestClient(app) as client:
        response = client.options(
            "/api/v1/profile",
            headers={
                "Origin": "http://localhost:52058",
                "Access-Control-Request-Method": "GET",
            },
        )

    assert response.status_code == 200
    assert response.headers.get("access-control-allow-origin") == "http://localhost:52058"
