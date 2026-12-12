"""Opt out of optional InsightFlow email by proving possession of its signed link."""

import hashlib
import hmac
import os
import re
from urllib.parse import urlsplit
from uuid import UUID

from fastapi import APIRouter, Form, HTTPException, Query
from fastapi.responses import HTMLResponse
from sqlalchemy import text

from core.db import SessionLocal


_PATH = "/email/unsubscribe"
_PUBLIC_PATH = "/v1/authz" + _PATH
_TOKEN = re.compile(r"([0-9a-f]{64})\.([0-9a-f]{64})")
_HEADERS = {
    "Cache-Control": "no-store",
    "Referrer-Policy": "no-referrer",
    "Content-Security-Policy": "default-src 'none'; form-action 'self'; frame-ancestors 'none'; base-uri 'none'",
    "X-Content-Type-Options": "nosniff",
    "X-Robots-Tag": "noindex, nofollow",
}
router = APIRouter()


class UnsubscribeConfigurationError(RuntimeError):
    """Notification email requires a working unsubscribe configuration."""


def _signature(recipient_digest: str) -> str:
    secret = os.environ.get("INSIGHTFLOW_EMAIL_UNSUBSCRIBE_SECRET", "").strip().encode()
    if len(secret) < 32:
        raise UnsubscribeConfigurationError("The email unsubscribe signing secret is missing or too short.")
    return hmac.digest(secret, f"insightflow:notification-unsubscribe:v1:{recipient_digest}".encode(), "sha256").hex()


def notification_unsubscribe_url(auth_user_id: str) -> str | None:
    """Return the recipient's signed link, or suppress optional mail after opt-out."""
    recipient_digest = hashlib.sha256(UUID(auth_user_id).bytes).hexdigest()
    signature = _signature(recipient_digest)
    origin = os.environ.get("INSIGHTFLOW_EMAIL_UNSUBSCRIBE_ORIGIN", "").strip().rstrip("/")
    parsed = urlsplit(origin)
    if (parsed.scheme != "https" or not parsed.hostname or parsed.username is not None
            or parsed.path or parsed.query or parsed.fragment):
        raise UnsubscribeConfigurationError("The email unsubscribe origin must be a public HTTPS origin.")

    with SessionLocal() as db:
        opted_out = db.execute(text("""
            SELECT 1 FROM email_notification_opt_outs WHERE recipient_digest = :recipient
        """), {"recipient": recipient_digest}).scalar_one_or_none()
    if opted_out is not None:
        return None
    return f"{origin}{_PUBLIC_PATH}?token={recipient_digest}.{signature}"


def _verified_recipient(token: str) -> str:
    match = _TOKEN.fullmatch(token)
    if match is None:
        raise HTTPException(400, "This unsubscribe link is invalid.", headers=_HEADERS)
    recipient_digest, signature = match.groups()
    try:
        expected = _signature(recipient_digest)
    except UnsubscribeConfigurationError:
        raise HTTPException(503, "Unsubscribe is temporarily unavailable.", headers=_HEADERS) from None
    if not hmac.compare_digest(signature, expected):
        raise HTTPException(400, "This unsubscribe link is invalid.", headers=_HEADERS)
    return recipient_digest


@router.get(_PATH, response_class=HTMLResponse)
def confirm_unsubscribe(token: str = "") -> HTMLResponse:
    _verified_recipient(token)
    return HTMLResponse(
        '<!doctype html><html lang="en"><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width, initial-scale=1">'
        '<title>Unsubscribe from InsightFlow notifications</title>'
        '<main><h1>Unsubscribe from InsightFlow notifications</h1>'
        '<p>Stop receiving optional workspace notification emails.</p>'
        f'<form method="post" action="{_PUBLIC_PATH}">'
        f'<input type="hidden" name="token" value="{token}">'
        '<button type="submit">Unsubscribe</button></form></main></html>',
        headers=_HEADERS,
    )


@router.post(_PATH, response_class=HTMLResponse)
def unsubscribe(
    token: str = Form(default=""),
    signed_token: str = Query(default="", alias="token"),
    one_click: str = Form(default="", alias="List-Unsubscribe"),
) -> HTMLResponse:
    if signed_token or one_click:
        if token or not signed_token or one_click != "One-Click":
            raise HTTPException(400, "Invalid one-click request.", headers=_HEADERS)
        token = signed_token
    recipient_digest = _verified_recipient(token)
    with SessionLocal.begin() as db:
        db.execute(text("""
            INSERT INTO email_notification_opt_outs (recipient_digest)
            VALUES (:recipient) ON CONFLICT (recipient_digest) DO NOTHING
        """), {"recipient": recipient_digest})
    return HTMLResponse(
        '<!doctype html><html lang="en"><meta charset="utf-8">'
        '<meta name="viewport" content="width=device-width, initial-scale=1">'
        '<title>Unsubscribed from InsightFlow notifications</title>'
        '<main><h1>You’re unsubscribed</h1>'
        '<p>InsightFlow will stop sending these optional workspace notification emails.</p></main></html>',
        headers=_HEADERS,
    )
