"""FastAPI application entrypoint for EnviroWatch."""

from collections.abc import AsyncIterator
from contextlib import asynccontextmanager
import logging

import asyncpg
from fastapi import FastAPI, Request
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import JSONResponse

from app.api.v1 import api_v1_router
from app.core.config import Settings, get_settings
from app.core.db import check_db_connectivity, close_db_pool, create_db_pool
from app.core.errors import register_error_handlers

logger = logging.getLogger(__name__)


def create_app(settings: Settings | None = None) -> FastAPI:
    """Create and configure the FastAPI modular-monolith application."""
    resolved_settings = settings or get_settings()

    @asynccontextmanager
    async def lifespan(app: FastAPI) -> AsyncIterator[None]:
        raw_dsn = (
            resolved_settings.DATABASE_URL.get_secret_value().strip()
            if resolved_settings.DATABASE_URL is not None
            else ""
        )
        app.state.db_configured = bool(raw_dsn)
        app.state.db_pool = None

        if raw_dsn:
            try:
                app.state.db_pool = await create_db_pool(raw_dsn)
            except (OSError, asyncpg.PostgresError, TimeoutError, ValueError) as exc:
                logger.warning("Database pool initialization failed: %s", type(exc).__name__)

        try:
            yield
        finally:
            await close_db_pool(getattr(app.state, "db_pool", None))

    allowed_origins = [
        origin.strip()
        for origin in (resolved_settings.ALLOWED_CORS_ORIGINS or "").split(",")
        if origin.strip() and origin.strip() != "*"
    ]
    app = FastAPI(title="EnviroWatch API", version="0.1.0", lifespan=lifespan)
    app.add_middleware(
        CORSMiddleware,
        allow_origins=allowed_origins,
        allow_origin_regex=r"^https?://(localhost|127\.0\.0\.1)(:\d+)?$",
        allow_credentials=False,
        allow_methods=["GET", "POST", "PUT", "PATCH", "DELETE", "OPTIONS"],
        allow_headers=["Authorization", "Content-Type", "Accept"],
    )
    app.state.settings = resolved_settings
    app.state.db_configured = False
    app.state.db_pool = None
    register_error_handlers(app)
    app.include_router(api_v1_router)

    @app.get("/api/v1/health", response_model=None)
    async def health_check(request: Request) -> dict[str, str] | JSONResponse:
        if not getattr(request.app.state, "db_configured", False):
            return {"status": "ok", "db": "unconfigured"}

        is_ready = await check_db_connectivity(getattr(request.app.state, "db_pool", None))
        if not is_ready:
            return JSONResponse(
                status_code=503,
                content={"status": "degraded", "db": "unavailable"},
            )
        return {"status": "ok", "db": "ok"}

    return app


app = create_app()
