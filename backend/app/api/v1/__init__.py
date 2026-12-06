"""Version 1 API router aggregation."""

from fastapi import APIRouter

from app.api.v1.alerts import router as alerts_router
from app.api.v1.cleanups import router as cleanups_router
from app.api.v1.map_features import router as map_features_router
from app.api.v1.moderation import router as moderation_router
from app.api.v1.profile import router as profile_router
from app.api.v1.reports import router as reports_router

api_v1_router = APIRouter(prefix="/api/v1")
api_v1_router.include_router(profile_router)
api_v1_router.include_router(reports_router)
api_v1_router.include_router(map_features_router)
api_v1_router.include_router(alerts_router)
api_v1_router.include_router(cleanups_router)
api_v1_router.include_router(moderation_router)
