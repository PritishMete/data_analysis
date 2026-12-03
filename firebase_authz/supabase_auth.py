from __future__ import annotations

import os
import json
import urllib.error
import urllib.request
from functools import lru_cache
from typing import Any

import jwt
from jwt import PyJWKClient

from .service import AuthenticationRequired
from . import registration_diagnostics

JWT_CLOCK_SKEW_LEEWAY_SECONDS = 10


class SupabaseAuthUnavailable(Exception):
    """Supabase Auth could not be reached or returned a transient failure."""



def _setting(name: str, default: str = "") -> str:
    return os.getenv(name, default).strip()


def _project_url() -> str:
    value = _setting("SUPABASE_URL")
    if not value:
        ref = _setting("SUPABASE_PROJECT_REF")
        value = f"https://{ref}.supabase.co" if ref else ""
    return value.rstrip("/")


def _issuer() -> str:
    return _setting("SUPABASE_AUTH_ISSUER", f"{_project_url()}/auth/v1")


def _publishable_key() -> str:
    return _setting("SUPABASE_PUBLISHABLE_KEY") or _setting(
        "INSIGHTFLOW_SUPABASE_PUBLISHABLE_KEY"
    )


@lru_cache(maxsize=4)
def _jwks_client(url: str) -> PyJWKClient:
    return PyJWKClient(url, cache_jwk_set=True, lifespan=300)


def _fetch_supabase_user(token: str, subject: str | None = None) -> dict[str, Any]:
    """Validate the access token against Supabase Auth and return its user.

    This is the authoritative verification path for legacy HS256 projects.
    It also gives the backend a safe fallback for token states that cannot be
    verified through the public JWKS endpoint.
    """
    registration_diagnostics.stage("SUPABASE_USER_LOOKUP_START")
    key = _publishable_key()
    if not key:
        raise SupabaseAuthUnavailable("Supabase authentication is not configured.")
    request = urllib.request.Request(
        f"{_project_url()}/auth/v1/user",
        headers={
            "apikey": key,
            "Authorization": f"Bearer {token}",
        },
        method="GET",
    )
    try:
        with urllib.request.urlopen(request, timeout=10) as response:
            user = json.loads(response.read())
    except urllib.error.HTTPError as exc:
        # Invalid/revoked credentials are genuine authentication failures.
        # Rate limits and upstream 5xx responses are temporary service failures.
        if exc.code in (400, 401, 403):
            raise AuthenticationRequired("Supabase authentication failed.") from exc
        raise SupabaseAuthUnavailable(
            "Supabase Auth is temporarily unavailable."
        ) from exc
    except (urllib.error.URLError, TimeoutError, OSError, ConnectionError,
            json.JSONDecodeError, UnicodeDecodeError) as exc:
        raise SupabaseAuthUnavailable(
            "Supabase Auth is temporarily unavailable."
        ) from exc
    user_id = str(user.get("id") or "").strip() if isinstance(user, dict) else ""
    if not user_id or (subject is not None and user_id != subject):
        raise AuthenticationRequired("Supabase user identity does not match the token.")
    registration_diagnostics.stage("SUPABASE_USER_LOOKUP_COMPLETE")
    return user


def _confirmed_supabase_user(token: str, subject: str) -> bool:
    """Read confirmed state from Supabase Auth, never from client claims."""
    return bool(_fetch_supabase_user(token, subject).get("email_confirmed_at"))


def _claims_from_supabase_user(token: str) -> tuple[dict[str, Any], dict[str, Any]]:
    try:
        user = _fetch_supabase_user(token)
        subject = str(user.get("id") or "").strip()
        if not subject:
            raise AuthenticationRequired("Supabase authentication failed.")
        return (
            {
                "sub": subject,
                "email": user.get("email"),
                "email_confirmed_at": user.get("email_confirmed_at"),
                "phone": user.get("phone"),
                "phone_confirmed_at": user.get("phone_confirmed_at"),
                "aud": "authenticated",
            },
            user,
        )
    except (AuthenticationRequired, SupabaseAuthUnavailable):
        raise
    except Exception as exc:
        raise SupabaseAuthUnavailable(
            "Supabase Auth is temporarily unavailable."
        ) from exc


def verify_supabase_access_token(token: str, require_email_verified: bool = True) -> dict[str, Any]:
    """Verify a Supabase Auth access token without using a signing secret."""
    if not token:
        raise AuthenticationRequired("Supabase authentication required.")
    issuer = _issuer()
    if not issuer or not _project_url():
        raise SupabaseAuthUnavailable("Supabase authentication is not configured.")

    authoritative_user: dict[str, Any] | None = None
    try:
        algorithm = str(jwt.get_unverified_header(token).get("alg") or "").upper()
    except jwt.InvalidTokenError as exc:
        raise AuthenticationRequired("Supabase authentication failed.") from exc

    if algorithm == "HS256":
        # Legacy Supabase projects do not expose an asymmetric key in JWKS.
        # Let Supabase Auth validate those tokens without storing its signing
        # secret in this backend.
        claims, authoritative_user = _claims_from_supabase_user(token)
        registration_diagnostics.stage("SUPABASE_AUTH_SERVER_FALLBACK_COMPLETE")
    elif algorithm in {"ES256", "RS256"}:
        try:
            signing_key = _jwks_client(
                f"{_project_url()}/auth/v1/.well-known/jwks.json"
            ).get_signing_key_from_jwt(token)
        except Exception:
            # JWKS discovery can be temporarily unavailable or miss a rotated
            # key; Supabase Auth remains the authoritative fallback.
            claims, authoritative_user = _claims_from_supabase_user(token)
            registration_diagnostics.stage("SUPABASE_AUTH_SERVER_FALLBACK_COMPLETE")
        else:
            try:
                claims = jwt.decode(
                    token,
                    signing_key.key,
                    algorithms=["ES256", "RS256"],
                    audience=_setting("SUPABASE_AUTH_AUDIENCE", "authenticated"),
                    issuer=issuer,
                    leeway=JWT_CLOCK_SKEW_LEEWAY_SECONDS,
                    options={"require": ["sub", "exp", "iat"]},
                )
                registration_diagnostics.stage("JWKS_OR_TOKEN_VERIFICATION_COMPLETE")
            except jwt.InvalidTokenError as exc:
                raise AuthenticationRequired("Supabase authentication failed.") from exc
    else:
        raise AuthenticationRequired("Unsupported Supabase token signing algorithm.")
    subject = str(claims.get("sub") or "").strip()
    if not subject:
        raise AuthenticationRequired("Supabase authentication failed.")
    claims["uid"] = subject
    claims["provider"] = "supabase"
    # Always consult Auth for current session and contact state. This prevents
    # stale client claims from bypassing revocation or email verification.
    if authoritative_user is None:
        authoritative_user = _fetch_supabase_user(token, subject)
    claims["email_verified"] = bool(authoritative_user.get("email_confirmed_at"))
    claims["email_confirmed_at"] = authoritative_user.get("email_confirmed_at")
    claims["phone"] = authoritative_user.get("phone")
    claims["phone_confirmed_at"] = authoritative_user.get("phone_confirmed_at")
    if require_email_verified and not claims["email_verified"]:
        raise AuthenticationRequired("Email verification required.")
    return claims
