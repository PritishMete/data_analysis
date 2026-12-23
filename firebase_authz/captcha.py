"""Verify a fresh hCaptcha or Turnstile token before the application's Google OAuth UI.

Password and signup CAPTCHA tokens are verified by Supabase Auth, not this
endpoint. A Google verification response is not a login session or permission.
"""
from __future__ import annotations

import http.client
import json
import logging
import os
import re
from urllib.parse import urlencode

from fastapi import APIRouter, HTTPException, Request, Response
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from fastapi.routing import APIRoute
from pydantic import BaseModel, ConfigDict, Field, SecretStr, field_validator

class _CaptchaRoute(APIRoute):
    """Never reflect invalid request bodies or CAPTCHA tokens in 422 errors."""

    def get_route_handler(self):
        handler = super().get_route_handler()

        async def safe_handler(request):
            try:
                return await handler(request)
            except RequestValidationError:
                return JSONResponse(
                    status_code=422,
                    content={"detail": "Invalid CAPTCHA request."},
                    headers={"Cache-Control": "no-store"},
                )

        return safe_handler


router = APIRouter(route_class=_CaptchaRoute)
_PROVIDER_HOST = "challenges.cloudflare.com"
_PROVIDER_PATH = "/turnstile/v0/siteverify"
_ACTION = "google_sign_in"
_HCAPTCHA_PREFIX = "hcaptcha:"
_HCAPTCHA_LIMIT = 16384
_TURNSTILE_LIMIT = 2048


class CaptchaRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    token: SecretStr = Field(
        min_length=1, max_length=_HCAPTCHA_LIMIT + len(_HCAPTCHA_PREFIX), repr=False
    )

    @field_validator("token")
    @classmethod
    def check_proof(cls, value: SecretStr) -> SecretStr:
        raw = value.get_secret_value()
        tagged = raw.startswith(_HCAPTCHA_PREFIX)
        proof = raw.removeprefix(_HCAPTCHA_PREFIX)
        limit = _HCAPTCHA_LIMIT if tagged else _TURNSTILE_LIMIT
        if not proof.strip() or len(proof) > limit or proof != proof.strip():
            raise ValueError("Invalid CAPTCHA response.")
        return value


def _siteverify(secret: str, token: str, *, hcaptcha_sitekey: str = "") -> dict:
    # Fixed TLS destination; no redirects or client-supplied URLs.
    connection = http.client.HTTPSConnection("api.hcaptcha.com" if hcaptcha_sitekey else _PROVIDER_HOST, timeout=8)
    try:
        connection.request(
            "POST",
            "/siteverify" if hcaptcha_sitekey else _PROVIDER_PATH,
            body=urlencode({"secret": secret, "response": token, **({"sitekey": hcaptcha_sitekey} if hcaptcha_sitekey else {})}),
            headers={"Content-Type": "application/x-www-form-urlencoded"},
        )
        response = connection.getresponse()
        if response.status != 200:
            raise ValueError("CAPTCHA provider unavailable")
        data = json.loads(response.read(16384))
        if not isinstance(data, dict):
            raise ValueError("Invalid CAPTCHA provider response")
        return data
    finally:
        connection.close()


_PROVIDER_ERRORS = (
    "invalid-input-secret", "missing-input-secret", "sitekey-secret-mismatch",
    "not-using-dummy-passcode", "expired-input-response", "already-seen-response",
    "invalid-input-response", "missing-input-response", "timeout-or-duplicate",
    "bad-request", "internal-error", "invalid-remoteip", "missing-remoteip",
)


def _rejection_reason(
    result: dict, *, alternate: bool, allowed_hosts: set[str], origins: list[str],
) -> str | None:
    """Only fixed labels may reach the log. Do not record provider data."""
    if result.get("success") is not True:
        errors = result.get("error-codes")
        if isinstance(errors, list):
            for code in _PROVIDER_ERRORS:
                if code in errors:
                    return code
        return "provider-rejected"
    # hCaptcha verifies the expected sitekey in _siteverify. Its hostname
    # is browser-derived statistical metadata, not an authentication signal.
    # Check the exact HTTPS origin for browser calls. Keep the existing
    # hostname check for originless clients and Turnstile.
    if alternate and origins:
        if len(origins) != 1 or origins[0] not in {f"https://{host}" for host in allowed_hosts}:
            return "origin-mismatch"
        return None
    if not alternate and result.get("action") != _ACTION:
        return "action-mismatch"
    hostname = result.get("hostname")
    if not isinstance(hostname, str) or not hostname:
        return "hostname-missing"
    if hostname == "not-provided":
        return "hostname-not-provided"
    if hostname.lower() not in allowed_hosts:
        return "hostname-mismatch"
    return None


@router.post("/captcha/google", status_code=204)
def verify_google_captcha(req: CaptchaRequest, request: Request) -> Response:
    secret = os.getenv("INSIGHTFLOW_TURNSTILE_SECRET_KEY", "").strip()
    allowed_hosts = {
        host.strip().lower()
        for host in os.getenv(
            "INSIGHTFLOW_TURNSTILE_ALLOWED_HOSTNAMES",
            "insightflow-3e8.pages.dev",
        ).split(",")
        if host.strip()
    }
    token = req.token.get_secret_value().strip()
    alternate = token.startswith(_HCAPTCHA_PREFIX)
    if alternate:
        token = token.removeprefix(_HCAPTCHA_PREFIX)
        secret = os.getenv("INSIGHTFLOW_HCAPTCHA_SECRET_KEY", "").strip()
        sitekey = os.getenv("INSIGHTFLOW_HCAPTCHA_SITE_KEY", "").strip()
        if not sitekey or sitekey.startswith(("10000000-", "20000000-", "30000000-")) or secret == "0" * 42:
            raise HTTPException(503, "CAPTCHA verification unavailable.")
    # Cloudflare dummy secrets are reserved for the isolated Supabase tests.
    # Both providers require production configuration and a nonempty host policy.
    if not secret or not allowed_hosts or re.fullmatch(r"[123]x0+AA", secret):
        raise HTTPException(503, "CAPTCHA verification unavailable.")
    if not token:
        raise HTTPException(403, "CAPTCHA verification failed.")
    try:
        result = _siteverify(secret, token, hcaptcha_sitekey=sitekey) if alternate else _siteverify(secret, token)
    except (OSError, ValueError, http.client.HTTPException):
        # Never log or reflect a secret, token, or provider payload.
        raise HTTPException(503, "CAPTCHA verification unavailable.") from None
    reason = _rejection_reason(
        result, alternate=alternate, allowed_hosts=allowed_hosts,
        origins=request.headers.getlist("origin"),
    )
    if reason:
        logging.getLogger(__name__).warning(
            "google_captcha_rejected provider=%s reason=%s",
            "hcaptcha" if alternate else "turnstile", reason,
        )
        raise HTTPException(403, "CAPTCHA verification failed.")
    return Response(status_code=204, headers={"Cache-Control": "no-store"})
