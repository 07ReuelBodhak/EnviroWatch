"""Unit tests for Supabase JWT verification (using ephemeral test doubles only)."""

from datetime import datetime, timedelta, timezone
from types import SimpleNamespace
from uuid import UUID, uuid4

from cryptography.hazmat.primitives.asymmetric import ec
from fastapi import Depends
from fastapi.testclient import TestClient
import jwt
from jwt import PyJWKClientError
from pydantic import SecretStr
import pytest

from app.core import auth
from app.core.auth import get_current_user_id
from app.core.config import Settings
from app.main import create_app

_TEST_SUPABASE_URL = "https://example-project.supabase.co"
_TEST_ISSUER = f"{_TEST_SUPABASE_URL}/auth/v1"


def _make_protected_client(settings: Settings) -> TestClient:
    app = create_app(settings)

    @app.get("/_test/protected")
    async def protected(user_id: UUID = Depends(get_current_user_id)) -> dict[str, str]:
        return {"user_id": str(user_id)}

    return TestClient(app)


def _generate_es256_test_double_keys() -> tuple[ec.EllipticCurvePrivateKey, ec.EllipticCurvePublicKey]:
    """Generate an ephemeral ES256 keypair strictly as a test double."""
    private_key = ec.generate_private_key(ec.SECP256R1())
    return private_key, private_key.public_key()


def _claims(
    sub: str | None = None,
    exp_delta: timedelta = timedelta(minutes=15),
    aud: str = "authenticated",
    iss: str = _TEST_ISSUER,
) -> dict[str, object]:
    now = datetime.now(timezone.utc)
    payload: dict[str, object] = {
        "exp": int((now + exp_delta).timestamp()),
        "aud": aud,
        "iss": iss,
    }
    if sub is not None:
        payload["sub"] = sub
    return payload


def test_missing_or_malformed_auth_header_returns_401() -> None:
    client = _make_protected_client(Settings(SUPABASE_URL=_TEST_SUPABASE_URL))

    resp_missing = client.get("/_test/protected")
    assert resp_missing.status_code == 401
    assert resp_missing.json()["error"]["code"] == "AUTH_REQUIRED"

    resp_basic = client.get("/_test/protected", headers={"Authorization": "Basic abc123"})
    assert resp_basic.status_code == 401
    assert resp_basic.json()["error"]["code"] == "AUTH_REQUIRED"


def test_es256_valid_token_and_jwks_caching(monkeypatch: pytest.MonkeyPatch) -> None:
    private_key, public_key = _generate_es256_test_double_keys()
    user_id = uuid4()
    token = jwt.encode(_claims(sub=str(user_id)), private_key, algorithm="ES256", headers={"kid": "k1"})

    calls = 0

    class FakeJWKClient:
        def get_signing_key_from_jwt(self, _: str) -> SimpleNamespace:
            return SimpleNamespace(key=public_key)

    def fake_get_jwk_client(url: str) -> FakeJWKClient:
        nonlocal calls
        calls += 1
        assert url == f"{_TEST_ISSUER}/.well-known/jwks.json"
        return FakeJWKClient()

    monkeypatch.setattr(auth, "get_jwk_client", fake_get_jwk_client)
    client = _make_protected_client(Settings(SUPABASE_URL=_TEST_SUPABASE_URL, SUPABASE_JWT_ALGORITHM="ES256"))

    resp = client.get("/_test/protected", headers={"Authorization": f"Bearer {token}"})
    assert resp.status_code == 200
    assert resp.json() == {"user_id": str(user_id)}
    assert calls == 1


def test_jwks_fetch_failure_returns_401_without_url_leak(monkeypatch: pytest.MonkeyPatch) -> None:
    private_key, _ = _generate_es256_test_double_keys()
    token = jwt.encode(_claims(sub=str(uuid4())), private_key, algorithm="ES256")

    class FailingJWKClient:
        def get_signing_key_from_jwt(self, _: str) -> SimpleNamespace:
            raise PyJWKClientError(f"Connection failed to {_TEST_ISSUER}")

    monkeypatch.setattr(auth, "get_jwk_client", lambda _: FailingJWKClient())
    client = _make_protected_client(Settings(SUPABASE_URL=_TEST_SUPABASE_URL, SUPABASE_JWT_ALGORITHM="ES256"))

    resp = client.get("/_test/protected", headers={"Authorization": f"Bearer {token}"})
    assert resp.status_code == 401
    assert resp.json()["error"]["code"] == "AUTH_REQUIRED"
    assert _TEST_SUPABASE_URL not in resp.text


def test_es256_rejects_missing_supabase_url() -> None:
    private_key, _ = _generate_es256_test_double_keys()
    token = jwt.encode(_claims(sub=str(uuid4())), private_key, algorithm="ES256")
    client = _make_protected_client(Settings(SUPABASE_URL=None, SUPABASE_JWT_ALGORITHM="ES256"))

    resp = client.get("/_test/protected", headers={"Authorization": f"Bearer {token}"})
    assert resp.status_code == 401
    assert resp.json()["error"]["code"] == "AUTH_REQUIRED"


def test_rejects_alg_none_and_algorithm_confusion() -> None:
    # Unsecured alg=none token
    alg_none_token = jwt.encode(_claims(sub=str(uuid4())), "", algorithm="none")
    client = _make_protected_client(
        Settings(
            SUPABASE_URL=_TEST_SUPABASE_URL,
            SUPABASE_JWT_ALGORITHM="ES256",
            SUPABASE_JWT_SECRET=SecretStr("test-double-hs256-secret-at-least-32-bytes"),
        )
    )
    assert client.get("/_test/protected", headers={"Authorization": f"Bearer {alg_none_token}"}).status_code == 401

    # HS256 token must be rejected when ES256 is configured (no silent fallback)
    hs_token = jwt.encode(
        _claims(sub=str(uuid4())),
        "test-double-hs256-secret-at-least-32-bytes",
        algorithm="HS256",
    )
    assert client.get("/_test/protected", headers={"Authorization": f"Bearer {hs_token}"}).status_code == 401


def test_rejects_expired_wrong_claims_and_non_uuid_sub(monkeypatch: pytest.MonkeyPatch) -> None:
    private_key, public_key = _generate_es256_test_double_keys()
    monkeypatch.setattr(
        auth,
        "get_jwk_client",
        lambda _: SimpleNamespace(get_signing_key_from_jwt=lambda __: SimpleNamespace(key=public_key)),
    )
    client = _make_protected_client(Settings(SUPABASE_URL=_TEST_SUPABASE_URL, SUPABASE_JWT_ALGORITHM="ES256"))

    bad_payloads = [
        _claims(sub=str(uuid4()), exp_delta=timedelta(minutes=-5)),
        _claims(sub=None),
        _claims(sub="not-a-uuid"),
        _claims(sub=str(uuid4()), aud="anon"),
        _claims(sub=str(uuid4()), iss="https://evil.example.com/auth/v1"),
        {"sub": str(uuid4()), "aud": "authenticated", "iss": _TEST_ISSUER},  # missing exp
    ]
    for payload in bad_payloads:
        token = jwt.encode(payload, private_key, algorithm="ES256")
        resp = client.get("/_test/protected", headers={"Authorization": f"Bearer {token}"})
        assert resp.status_code == 401
        assert resp.json()["error"]["code"] == "AUTH_REQUIRED"


def test_legacy_hs256_requires_explicit_config_and_non_empty_secret() -> None:
    secret = "test-double-hs256-secret-at-least-32-bytes"
    user_id = uuid4()
    token = jwt.encode(_claims(sub=str(user_id)), secret, algorithm="HS256")

    # Empty secret fails closed
    empty_client = _make_protected_client(
        Settings(SUPABASE_URL=_TEST_SUPABASE_URL, SUPABASE_JWT_ALGORITHM="HS256", SUPABASE_JWT_SECRET=SecretStr("   "))
    )
    assert empty_client.get("/_test/protected", headers={"Authorization": f"Bearer {token}"}).status_code == 401

    # Explicitly configured HS256 succeeds
    hs_client = _make_protected_client(
        Settings(SUPABASE_URL=_TEST_SUPABASE_URL, SUPABASE_JWT_ALGORITHM="HS256", SUPABASE_JWT_SECRET=SecretStr(secret))
    )
    resp = hs_client.get("/_test/protected", headers={"Authorization": f"Bearer {token}"})
    assert resp.status_code == 200
    assert resp.json() == {"user_id": str(user_id)}
