"""Unit tests for asyncpg pool configuration and DB health readiness (test doubles only)."""

from contextlib import asynccontextmanager
from typing import Any

import asyncpg
from fastapi.testclient import TestClient
from pydantic import SecretStr
import pytest

from app.core import db
from app.core.config import Settings
from app.main import create_app

_TEST_DSN = "postgresql://postgres:test_double_secret@db.example.supabase.co:6543/postgres?sslmode=require"


@pytest.mark.anyio
async def test_create_db_pool_disables_statement_cache_for_supavisor(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    captured: dict[str, Any] = {}

    async def fake_create_pool(**kwargs: Any) -> object:
        captured.update(kwargs)
        return object()

    monkeypatch.setattr(asyncpg, "create_pool", fake_create_pool)
    await db.create_db_pool(_TEST_DSN)

    assert captured["dsn"] == _TEST_DSN
    assert captured["min_size"] == 0
    assert captured["max_size"] == 5
    assert captured["timeout"] == 5
    assert captured["command_timeout"] == 10
    assert captured["statement_cache_size"] == 0
    assert "server_settings" not in captured


def test_health_returns_ok_when_select_1_succeeds(monkeypatch: pytest.MonkeyPatch) -> None:
    queries: list[str] = []

    class FakeConn:
        async def fetchval(self, query: str) -> int:
            queries.append(query)
            return 1

    class FakePool:
        @asynccontextmanager
        async def acquire(self, timeout: int = 5):  # noqa: ANN202
            yield FakeConn()

        async def close(self) -> None:
            return None

    async def fake_create_db_pool(_: str) -> FakePool:
        return FakePool()

    monkeypatch.setattr("app.main.create_db_pool", fake_create_db_pool)
    app = create_app(Settings(DATABASE_URL=SecretStr(_TEST_DSN)))

    with TestClient(app) as client:
        resp = client.get("/api/v1/health")

    assert resp.status_code == 200
    assert resp.json() == {"status": "ok", "db": "ok"}
    assert queries == ["SELECT 1"]


def test_health_returns_503_when_pool_init_fails_without_dsn_leak(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    async def failing_create_db_pool(_: str) -> None:
        raise OSError(f"Connection refused for {_TEST_DSN}")

    monkeypatch.setattr("app.main.create_db_pool", failing_create_db_pool)
    app = create_app(Settings(DATABASE_URL=SecretStr(_TEST_DSN)))

    with TestClient(app) as client:
        resp = client.get("/api/v1/health")

    assert resp.status_code == 503
    assert resp.json() == {"status": "degraded", "db": "unavailable"}
    assert "test_double_secret" not in resp.text
    assert "db.example.supabase.co" not in resp.text


def test_health_returns_503_when_select_1_fails(monkeypatch: pytest.MonkeyPatch) -> None:
    class FailingConn:
        async def fetchval(self, _: str) -> int:
            raise asyncpg.PostgresConnectionError("db unreachable")

    class FakePool:
        @asynccontextmanager
        async def acquire(self, timeout: int = 5):  # noqa: ANN202
            yield FailingConn()

        async def close(self) -> None:
            return None

    async def fake_create_db_pool(_: str) -> FakePool:
        return FakePool()

    monkeypatch.setattr("app.main.create_db_pool", fake_create_db_pool)
    app = create_app(Settings(DATABASE_URL=SecretStr(_TEST_DSN)))

    with TestClient(app) as client:
        resp = client.get("/api/v1/health")

    assert resp.status_code == 503
    assert resp.json() == {"status": "degraded", "db": "unavailable"}
