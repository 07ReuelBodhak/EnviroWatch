"""Supabase JWT verification and FastAPI authentication dependency."""

from functools import lru_cache
import logging
from typing import Any
from uuid import UUID

from fastapi import Depends, Request
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
import jwt
from jwt import PyJWKClient, PyJWKClientError, PyJWTError

from app.core.config import Settings, get_settings
from app.core.errors import AuthError

logger = logging.getLogger(__name__)
_bearer_scheme = HTTPBearer(auto_error=False)


@lru_cache(maxsize=4)
def get_jwk_client(jwks_url: str) -> PyJWKClient:
    """Return a cached JWKS client for a Supabase project."""
    return PyJWKClient(jwks_url, cache_jwk_set=True, lifespan=300, timeout=5.0)


def _supabase_issuer(supabase_url: str | None) -> str | None:
    if not supabase_url or not supabase_url.strip():
        return None
    return f"{supabase_url.strip().rstrip('/')}/auth/v1"


def verify_jwt_claims(token: str, settings: Settings) -> dict[str, Any]:
    """Verify a Supabase JWT and return its decoded claims dictionary."""
    alg = settings.SUPABASE_JWT_ALGORITHM
    issuer = _supabase_issuer(settings.SUPABASE_URL)

    try:
        if alg in ("ES256", "RS256"):
            if not issuer:
                raise AuthError()
            jwks_url = f"{issuer}/.well-known/jwks.json"
            signing_key = get_jwk_client(jwks_url).get_signing_key_from_jwt(token)
            payload = jwt.decode(
                token,
                signing_key.key,
                algorithms=[alg],
                audience=settings.SUPABASE_JWT_AUDIENCE,
                issuer=issuer,
                leeway=30,
                options={"require": ["exp", "sub", "aud", "iss"]},
            )
        elif alg == "HS256":
            secret = (
                settings.SUPABASE_JWT_SECRET.get_secret_value().strip()
                if settings.SUPABASE_JWT_SECRET is not None
                else ""
            )
            if not secret:
                raise AuthError()
            required_claims = ["exp", "sub", "aud"] + (["iss"] if issuer else [])
            payload = jwt.decode(
                token,
                secret,
                algorithms=["HS256"],
                audience=settings.SUPABASE_JWT_AUDIENCE,
                issuer=issuer,
                leeway=30,
                options={"require": required_claims},
            )
        else:
            raise AuthError()

        UUID(str(payload["sub"]))
        return dict(payload)
    except AuthError:
        raise
    except (PyJWKClientError, PyJWTError, OSError, ValueError, KeyError) as exc:
        logger.warning("JWT verification failed: %s", type(exc).__name__)
        raise AuthError() from exc


def verify_jwt_token(token: str, settings: Settings) -> UUID:
    """Verify a Supabase JWT and return the authenticated user's UUID."""
    claims = verify_jwt_claims(token, settings)
    return UUID(str(claims["sub"]))


def _resolve_settings(request: Request) -> Settings:
    app_settings = getattr(request.app.state, "settings", None)
    return app_settings if isinstance(app_settings, Settings) else get_settings()


async def get_current_user_id(
    request: Request,
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer_scheme),
) -> UUID:
    """FastAPI dependency that enforces Bearer JWT auth and returns user UUID."""
    if credentials is None or credentials.scheme.lower() != "bearer" or not credentials.credentials:
        raise AuthError()
    settings = _resolve_settings(request)
    return verify_jwt_token(credentials.credentials, settings)


async def get_current_user_email(
    request: Request,
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer_scheme),
) -> str | None:
    """Return authenticated user's email claim from verified JWT when present."""
    if credentials is None or credentials.scheme.lower() != "bearer" or not credentials.credentials:
        raise AuthError()
    settings = _resolve_settings(request)
    claims = verify_jwt_claims(credentials.credentials, settings)
    email = claims.get("email")
    return email.strip() if isinstance(email, str) and email.strip() else None
