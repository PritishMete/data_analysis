"""Private Telegram panel grants and confirmed Slice updates."""

import base64
import hashlib
import hmac
import json
import os
import re
import secrets
import time
from datetime import datetime, timedelta, timezone
from uuid import uuid4

from cryptography.fernet import Fernet
from sqlalchemy import text

from slice_notes import OPENING, NoteError, money, parse_note, preview, slice_state

_WINDOW = 300
_IST = timezone(timedelta(hours=5, minutes=30))
_COMMANDS = {
    "/unlock",
    "/lock",
    "/verify",
    "/balance",
    "/save",
    "/cancel",
    "/slice",
    "/expense",
    "/income",
}


def _mac(purpose, *parts):
    secret = os.environ["TELEGRAM_WEBHOOK_SECRET"]
    if not re.fullmatch(r"[A-Za-z0-9_-]{32,256}", secret):
        raise ValueError("Invalid webhook settings")
    body = json.dumps(["expenses-v1", purpose, *parts], separators=(",", ":")).encode()
    return hmac.new(secret.encode(), body, hashlib.sha256).digest()


def _capability(kind):
    nonce = secrets.token_urlsafe(24)
    return nonce + "." + _mac("capability", kind, nonce).hex()


def valid_capability(kind, value):
    if not isinstance(value, str) or not re.fullmatch(
        r"[A-Za-z0-9_-]{32}\.[0-9a-f]{64}", value
    ):
        return False
    nonce, digest = value.split(".")
    return hmac.compare_digest(_mac("capability", kind, nonce).hex(), digest)


def binding(owner, email):
    chat = os.environ["TELEGRAM_OWNER_ID"]
    if not re.fullmatch(r"[1-9][0-9]{4,15}", chat):
        raise ValueError("Invalid private owner")
    return _mac("pair", chat, str(owner), email.strip().lower()).hex()


def _access(db):
    row = db.execute(
        text("""
        SELECT a.*, u.email FROM personal_finance.telegram_access a
        JOIN auth.users u ON u.id=a.owner_id
        WHERE a.singleton AND u.email_confirmed_at IS NOT NULL
          AND u.deleted_at IS NULL AND NOT u.is_anonymous
          AND (u.banned_until IS NULL OR u.banned_until<=now())
        FOR UPDATE OF a
    """)
    ).one_or_none()
    if row and hmac.compare_digest(row.binding, binding(row.owner_id, row.email)):
        return row
    return None


def _reset(db):
    db.execute(
        text("""
        UPDATE personal_finance.telegram_access SET code_hash=NULL,
        grant_expires=0, draft=NULL WHERE singleton
    """),
    )


def _resend_window(sent_at, window_start, sends, now):
    # Both rules apply, including a send just before the hour resets.
    resend_at = sent_at + 60
    hourly_at = window_start + 3600 if sends >= 5 else 0
    return {
        "retry_after": max(0, max(hourly_at, resend_at) - now),
        "hourly_limit": hourly_at > now and hourly_at > resend_at,
    }


def _issue(db, row, now, challenge):
    from personal_expenses import _expense_code

    restart = row.window_start <= now - 3600
    window_start = now if restart else row.window_start
    sends = 1 if restart else row.sends + 1
    code = _expense_code(variable_digits=True)
    db.execute(
        text("""
        UPDATE personal_finance.telegram_access
        SET sent_at=:now, window_start=:start, sends=:sends, attempts=0,
          code_hash=:digest, grant_expires=0, draft=NULL WHERE singleton
    """),
        {
            "now": now,
            "start": window_start,
            "sends": sends,
            "digest": _mac("code", row.binding, now, challenge, code).hex(),
        },
    )
    return code, window_start, sends


def _verify(db, row, now, data):
    if (
        row.grant_expires
        or not row.code_hash
        or row.attempts >= 5
        or row.sent_at + _WINDOW <= now
    ):
        return {"error": "expired"}
    code = data.get("code")
    if not isinstance(code, str) or not re.fullmatch(r"[0-9]{6,10}", code):
        return {"error": "invalid_code"}
    expected = _mac("code", row.binding, row.sent_at, data["challenge"], code).hex()
    if not hmac.compare_digest(row.code_hash, expected):
        db.execute(
            text("""
            UPDATE personal_finance.telegram_access SET attempts=attempts+1 WHERE singleton
        """)
        )
        return {"error": "invalid_code"}
    grant = _capability("grant")
    # A positive grant_expires changes the digest slot from a one-use OTP
    # to the grant digest. Neither state can be used in place of the other.
    db.execute(
        text("""
        UPDATE personal_finance.telegram_access
        SET code_hash=:digest, grant_expires=:expires, draft=NULL WHERE singleton
    """),
        {"digest": _mac("panel", row.binding, grant).hex(), "expires": now + _WINDOW},
    )
    return {"grant": grant, "seconds": _WINDOW}


def _save(db, owner, entries):
    for month in {r["occurred"][:7] for r in entries}:
        start = datetime.fromisoformat(month + "-01").date()
        end = (start + timedelta(days=32)).replace(day=1)
        count = db.execute(
            text("""
            SELECT count(*) FROM personal_finance.entries
            WHERE owner_id=:owner AND occurred>=:start AND occurred<:end
        """),
            {"owner": owner, "start": start, "end": end},
        ).scalar_one()
        if count + sum(r["occurred"].startswith(month) for r in entries) > 5000:
            raise NoteError(
                "This would exceed 5,000 entries in a month. Nothing saved."
            )
    db.execute(
        text("""
        INSERT INTO personal_finance.entries (owner_id,entry_id,occurred,kind,category,description,paise)
        VALUES (:owner,:entry,:occurred,:kind,:category,:description,:paise)
    """),
        [
            dict(
                r,
                owner=owner,
                entry=str(uuid4()),
                kind="income" if r["paise"] > 0 else "expense",
                occurred=datetime.fromisoformat(r["occurred"]).date(),
                paise=abs(r["paise"]),
            )
            for r in entries
        ],
    )


def _ledger(db, row, command, note, sent):
    owner = row.owner_id
    if command == "/cancel":
        db.execute(
            text(
                "UPDATE personal_finance.telegram_access SET draft=NULL WHERE singleton"
            )
        )
        return "Preview cleared. Nothing added."
    if command == "/save":
        # The website serializes all its mutations on this row. Check the
        # balance again under the same lock before inserting the whole batch.
        db.execute(
            text("""
            SELECT 1 FROM personal_finance.unlocks WHERE owner_id=:owner FOR UPDATE
        """),
            {"owner": owner},
        )
    balance, has_opening = slice_state(db, owner)
    if command == "/balance":
        if balance is None:
            return "No Slice entries yet. Send an opening balance to get started."
        return f"Slice · {money(balance)} from your saved entries. This is not a bank feed."

    cipher = Fernet(base64.urlsafe_b64encode(_mac("draft", row.binding)))
    if command == "/save":
        if not row.draft:
            return "No pending preview. Nothing added."
        draft = json.loads(cipher.decrypt(row.draft.encode()))
        if not hmac.compare_digest(draft["id"].encode(), note.upper().encode()):
            return "Use the /save command from your latest preview."
        if draft["balance"] != balance or draft["opening"] != has_opening:
            raise NoteError(
                "Your balance changed. Send the note again to review the new total."
            )
        entries = draft["entries"]
        _save(db, owner, entries)
        db.execute(
            text(
                "UPDATE personal_finance.telegram_access SET draft=NULL WHERE singleton"
            )
        )
        return f"Saved {len(entries)} entries to My expenses. Slice balance {money(slice_state(db, owner)[0])}."

    if command in ("/expense", "/income"):
        if len(note.splitlines()) != 1 or re.search(r"[+-]", note):
            raise NoteError(
                "Use /expense 80 lunch or /income 500 refund. For multiple lines use /slice."
            )
        sign = "-" if command == "/expense" else "+"
        if re.match(r"^(?:₹|\d|INR |Rs\.? )", note, re.I):
            note = sign + note
        else:
            note = re.sub(r" (?=[₹\d])", " " + sign, note, count=1)
            if sign not in note:
                raise NoteError("Use /expense 80 lunch or /income 500 refund.")
    entries, total = parse_note(note, datetime.fromtimestamp(sent, _IST).date())
    if entries[0]["category"] == OPENING and balance is not None:
        raise NoteError(
            "Slice already has entries. Remove the opening balance to avoid counting it twice."
        )
    ref = secrets.token_hex(4).upper()
    draft = cipher.encrypt(
        json.dumps(
            {"id": ref, "entries": entries, "balance": balance, "opening": has_opening}
        ).encode()
    ).decode()
    db.execute(
        text(
            "UPDATE personal_finance.telegram_access SET draft=:draft WHERE singleton"
        ),
        {"draft": draft},
    )
    return {"message": preview(entries, total, balance), "confirmation": ref}


def _command(db, row, raw, now):
    if not isinstance(raw, str) or not raw.strip() or len(raw) > 4096:
        return {"error": "invalid"}
    first, *rest = raw.strip().split(maxsplit=1)
    command = first.lower()
    if command in {"/balance", "/cancel", "/save", "/expense", "/income", "/slice"}:
        note = rest[0] if rest else ""
    elif first.startswith("/") or re.fullmatch(r"[0-9]{6,10}", raw.strip()):
        return {"error": "invalid"}
    else:
        command, note = "/slice", raw.strip()
    try:
        message = _ledger(db, row, command, note, now)
        if isinstance(message, dict):
            return message
        return {"message": message}
    except NoteError as error:
        db.execute(
            text(
                "UPDATE personal_finance.telegram_access SET draft=NULL WHERE singleton"
            )
        )
        return {"message": str(error)}


def panel_action(engine, data):
    action = data["action"]
    with engine.begin() as db:
        row = _access(db)
        now = int(time.time())
        if not row:
            return {"error": "unpaired"}
        if action == "request":
            wait = _resend_window(row.sent_at, row.window_start, row.sends, now)
            if wait["retry_after"]:
                return {"error": "wait", **wait}
            challenge = _capability("challenge")
            code, window_start, sends = _issue(db, row, now, challenge)
            email = row.email
        elif action == "verify":
            return _verify(db, row, now, data)
        else:
            # The paired identity alone never authorizes expenses. Only the
            # currently unlocked panel holds this separate random capability.
            expected = _mac("panel", row.binding, data["grant"]).hex()
            if not row.grant_expires or not hmac.compare_digest(
                row.code_hash or "", expected
            ):
                return {"error": "locked"}
            if action == "lock" or row.grant_expires <= now:
                _reset(db)
                return {"error": "locked"}
            if action == "renew":
                db.execute(
                    text("""
                    UPDATE personal_finance.telegram_access
                    SET grant_expires=:expires WHERE singleton
                """),
                    {"expires": now + _WINDOW},
                )
                return {"seconds": _WINDOW}
            if action == "command":
                from telegram_private import count_action

                if count_action(db, now) > 10:
                    return {"error": "limit"}
                return _command(db, row, data.get("text"), now)
            return {"error": "invalid"}
    from firebase_authz.oracle_email import send_email

    send_email(
        email,
        "Your InsightFlow Telegram expense code",
        f"Your Telegram-only expense code is {code}. It expires in five minutes. "
        "Enter it only in the private expenses panel. Never send it in chat. "
        "If you did not request it, ignore this message.",
    )
    return {
        "challenge": challenge,
        "digits": len(code),
        **_resend_window(now, window_start, sends, int(time.time())),
    }


def expense_command(engine, msg):
    raw = msg["text"].strip()
    if not raw:
        return None
    command = raw.split(maxsplit=1)[0].lower()
    if command == "/lock":
        try:
            with engine.begin() as db:
                if not _access(db):
                    return "My expenses is not paired with this chat."
                _reset(db)
            return "Telegram expenses locked. Pending preview cleared."
        except Exception:
            return "Lock could not be confirmed. Close the panel and retry /lock."
    if command in _COMMANDS or (
        re.search(r"\d", raw)
        and not (
            isinstance(msg.get("reply_to_message"), dict)
            and msg["reply_to_message"].get("document")
        )
    ):
        return (
            "For privacy, enter codes and notes only inside private expenses. "
            "Nothing was saved from this message."
        )
    return None
