"""Small private Telegram Mini App endpoint, separate from the chat webhook."""

import base64
import hmac
import json
import os
import re
import time
from urllib.parse import parse_qsl

from telegram_expenses import panel_action, valid_capability

PATH = "/v1/telegram/expenses"
_ORIGIN = "https://insightflow-3e8.pages.dev"


def _owner_launch(raw):
    # Telegram's signed initData, never initDataUnsafe or an ID from the form.
    if not isinstance(raw, str) or not 1 <= len(raw) <= 8192:
        return False
    token = os.getenv("TELEGRAM_BOT_TOKEN")
    owner = os.getenv("TELEGRAM_OWNER_ID", "")
    if not token or not re.fullmatch(r"[1-9][0-9]{4,15}", owner):
        return False
    try:
        pairs = parse_qsl(
            raw,
            strict_parsing=True,
            keep_blank_values=True,
            max_num_fields=25,
            errors="strict",
        )
        values = dict(pairs)
        if len(pairs) != len(values) or any(
            not re.fullmatch(r"[a-z_]+", k) or "\n" in v or "\r" in v for k, v in pairs
        ):
            return False
        digest = values.pop("hash")
        body = "\n".join(f"{k}={v}" for k, v in sorted(values.items()))
        key = hmac.digest(b"WebAppData", token.encode(), "sha256")
        expected = hmac.digest(key, body.encode(), "sha256").hex()
        if not hmac.compare_digest(expected, digest):
            return False
        user = json.loads(values["user"])
        return (
            isinstance(user, dict)
            and type(user.get("id")) is int
            and user["id"] == int(owner)
            and not user.get("is_bot")
            and -30 <= time.time() - int(values["auth_date"]) < 300
        )
    except (TypeError, ValueError, KeyError, RecursionError):
        return False


def _reply(status, **data):
    return {
        "statusCode": status,
        "headers": {
            "Cache-Control": "no-store",
            "Content-Type": "application/json",
            "X-Content-Type-Options": "nosniff",
        },
        "body": json.dumps(data),
    }


def handle(event, engine):
    if event.get("requestContext", {}).get("http", {}).get("method") != "POST":
        return _reply(405, error="invalid")
    headers = {k.lower(): v for k, v in (event.get("headers") or {}).items()}
    if headers.get("origin") != _ORIGIN:
        return _reply(403, error="denied")
    if headers.get("content-type", "").split(";")[0].strip() != "application/json":
        return _reply(415, error="invalid")
    raw = event.get("body")
    if not isinstance(raw, str) or len(raw) > 24576:
        return _reply(400, error="invalid")
    try:
        data = json.loads(
            base64.b64decode(raw, validate=True)
            if event.get("isBase64Encoded")
            else raw
        )
        if not isinstance(data, dict) or not isinstance(data.get("action"), str):
            return _reply(400, error="invalid")
    except (ValueError, RecursionError):
        return _reply(400, error="invalid")
    if data["action"] == "request" and not _owner_launch(data.get("initData")):
        return _reply(403, error="reopen")
    if data["action"] not in {"request", "verify", "renew", "lock", "command"}:
        return _reply(400, error="invalid")
    try:
        if data["action"] != "request":
            kind = "challenge" if data["action"] == "verify" else "grant"
            if not valid_capability(kind, data.get(kind)):
                return _reply(403, error="locked")
        return _reply(200, **panel_action(engine, data))
    except Exception:  # Do not log launch data, codes, notes, or provider errors.
        return _reply(503, error="unavailable")
