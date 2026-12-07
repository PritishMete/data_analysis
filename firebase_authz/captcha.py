"""Verify a fresh Turnstile token before the application's Google OAuth UI.

Password and signup CAPTCHA tokens are verified by Supabase Auth, not this
endpoint. A Google verification response is not a login session or permission.
"""
from __future__ import annotations

import http.client
import json
import os
import re
from urllib.parse import urlencode

from fastapi import APIRouter, HTTPException, Response
from fastapi.exceptions import RequestValidationError
from fastapi.responses import JSONResponse
from fastapi.routing import APIRoute
from pydantic import BaseModel, ConfigDict, Field, SecretStr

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


class CaptchaRequest(BaseModel):
    model_config = ConfigDict(extra="forbid")
    token: SecretStr = Field(min_length=1, max_length=2048, repr=False)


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


@router.post("/captcha/google", status_code=204)
def verify_google_captcha(req: CaptchaRequest) -> Response:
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
    alternate = token.startswith("hcaptcha:")
    if alternate:
        token = token.removeprefix("hcaptcha:")
        secret = os.getenv("INSIGHTFLOW_HCAPTCHA_SECRET_KEY", "").strip()
        sitekey = os.getenv("INSIGHTFLOW_HCAPTCHA_SITE_KEY", "").strip()
        if not sitekey or sitekey.startswith(("10000000-", "20000000-", "30000000-")) or secret == "0" * 42:
            raise HTTPException(503, "CAPTCHA verification unavailable.")
    # Cloudflare dummy secrets are reserved for the isolated Supabase tests.
    # This real-provider endpoint requires a real secret and hostname/action.
    if not secret or not allowed_hosts or re.fullmatch(r"[123]x0+AA", secret):
        raise HTTPException(503, "CAPTCHA verification unavailable.")
    if not token:
        raise HTTPException(403, "CAPTCHA verification failed.")
    try:
        result = _siteverify(secret, token, hcaptcha_sitekey=sitekey) if alternate else _siteverify(secret, token)
    except (OSError, ValueError, http.client.HTTPException):
        # Never log or reflect a secret, token, or provider payload.
        raise HTTPException(503, "CAPTCHA verification unavailable.") from None
    hostname = result.get("hostname")
    if (
        result.get("success") is not True
        or (not alternate and result.get("action") != _ACTION)
        or not isinstance(hostname, str)
        or hostname.lower() not in allowed_hosts
    ):
        raise HTTPException(403, "CAPTCHA verification failed.")
    return Response(status_code=204, headers={"Cache-Control": "no-store"})
