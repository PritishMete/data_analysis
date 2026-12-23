"""Separate private chat and legacy panel grants with confirmed Slice updates."""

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

from slice_ledger import Table, export_command, from_draft, saved
from slice_notes import OPENING, NoteError, money, parse_note, preview, slice_state

_WINDOW = 300
_CHAT = "chat-v1"
_IST = timezone(timedelta(hours=5, minutes=30))
_COMMANDS = {
    "/expenses",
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
            "digest": _code_digest(row.binding, now, challenge, code),
        },
    )
    return code, window_start, sends


def _code_digest(binding, sent, challenge, code):
    prefix = "chat:" if challenge == _CHAT else ""
    return prefix + _mac("code", binding, sent, challenge, code).hex()


def _check_code(db, row, now, data):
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
    expected = _code_digest(row.binding, row.sent_at, data["challenge"], code)
    if not hmac.compare_digest(row.code_hash, expected):
        db.execute(
            text("""
            UPDATE personal_finance.telegram_access SET attempts=attempts+1 WHERE singleton
        """)
        )
        return {"error": "invalid_code"}
    return None


def _verify(db, row, now, data):
    error = _check_code(db, row, now, data)
    if error:
        return error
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


def _cipher(row):
    return Fernet(base64.urlsafe_b64encode(_mac("draft", row.binding)))


def current_view(db, row):
    if row.draft:
        return from_draft(json.loads(_cipher(row).decrypt(row.draft.encode())))
    return saved(db, row.owner_id)


def _ledger(db, row, command, note, sent, *, chat=False):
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

    cipher = _cipher(row)
    if command == "/save":
        if not row.draft:
            return "No pending preview. Nothing added."
        draft = json.loads(cipher.decrypt(row.draft.encode()))
        if draft.get("read_only"):
            return "Read-only preview. Nothing added. Use /cancel to see saved entries."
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
        message = f"Saved {len(entries)} entries to My expenses. Slice balance {money(slice_state(db, owner)[0])}."
        if chat:
            message += "\n/ledger for daily balances · /sheet for a one-use link · /pdf or /image for a copy."
        return message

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
    read_only = entries[0]["category"] == OPENING and balance is not None
    if read_only and not chat:
        raise NoteError(
            "Slice already has entries. Remove the opening balance to avoid counting it twice."
        )
    ref = secrets.token_hex(4).upper()
    details = {
        "id": ref,
        "entries": entries,
        "balance": balance,
        "opening": has_opening,
        "total": total,
        "read_only": read_only,
    }
    draft = cipher.encrypt(json.dumps(details).encode()).decode()
    db.execute(
        text(
            "UPDATE personal_finance.telegram_access SET draft=:draft WHERE singleton"
        ),
        {"draft": draft},
    )
    if chat and (len(entries) > 1 or read_only):
        table = from_draft(details).table()
        if read_only:
            return Table(
                f"{table}\n\nSlice already has entries. Read-only preview to avoid a second opening. /cancel returns to saved entries."
            )
        return {
            "message": Table(
                f"{table}\nCheck dates and signs. Ranges use the first day."
            ),
            "confirmation": ref,
        }
    return {"message": preview(entries, total, balance), "confirmation": ref}


def _command(db, row, raw, now, *, chat=False):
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
        message = _ledger(db, row, command, note, now, chat=chat)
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
        if (row.code_hash or "").startswith("chat:") and (
            action != "request" or (row.grant_expires or row.sent_at + _WINDOW) > now
        ):
            return {"error": "locked"}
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


_LOCKED = "Expenses locked. Send /expenses for a new email code."
_CHAT_HELP = (
    "Use /balance or send a note like -80 lunch. Review before saving. "
    "Use /ledger for daily balances, /sheet for a temporary link or /pdf and /image for copies that stay in chat. "
    "Send /lock to end access now. I lock after 5 minutes without an expense command."
)


def _chat_digest(row, deadline):
    return "chat:" + _mac("chat-grant", row.binding, row.sent_at, deadline).hex()


def _renew_chat(db, row, now, schedule):
    deadline = now + _WINDOW
    if deadline == row.grant_expires:
        return
    # The timer carries just a deadline. If scheduling fails the transaction
    # rolls back, including any ledger write. No unmonitored grant is issued.
    schedule(deadline)
    db.execute(
        text("""
        UPDATE personal_finance.telegram_access
        SET grant_expires=:deadline, code_hash=:digest WHERE singleton
        """),
        {"deadline": deadline, "digest": _chat_digest(row, deadline)},
    )


def _chat_grant(row):
    return bool(row.grant_expires) and hmac.compare_digest(
        row.code_hash or "", _chat_digest(row, row.grant_expires)
    )


def expire_chat(engine, deadline):
    """Claim an expired chat exactly once. An older timer cannot end a new grant."""
    with engine.begin() as db:
        row = _access(db)
        if not row or row.grant_expires != deadline or not _chat_grant(row):
            return False
        if deadline > int(time.time()):
            raise RuntimeError("Early expiry check")
        _reset(db)
        return True


def _chat_action(engine, msg, raw, command, schedule):
    with engine.begin() as db:
        row = _access(db)
        now = int(time.time())
        if not row:
            return "My expenses is not paired with this chat."
        if command == "/lock":
            _reset(db)
            return "Expenses locked. Pending preview cleared. Send /expenses to unlock."
        active = _chat_grant(row) and now < row.grant_expires
        if command in ("/expenses", "/unlock"):
            if active:
                _renew_chat(db, row, now, schedule)
                return "Expenses are unlocked. " + _CHAT_HELP
            wait = _resend_window(row.sent_at, row.window_start, row.sends, now)
            if wait["retry_after"]:
                return (
                    f"Wait {wait['retry_after']} seconds for another code. "
                    "If you requested one in this chat, send the latest valid code here."
                )
            expired = _chat_grant(row)
            code, _, _ = _issue(db, row, now, _CHAT)
            email = row.email
        elif command == "/verify" or raw.isdigit():
            if active:
                return "Already unlocked. Use /balance or /lock."
            if not (row.code_hash or "").startswith("chat:") or row.grant_expires:
                return _LOCKED
            code = raw if raw.isdigit() else raw[len("/verify") :].strip()
            error = _check_code(db, row, now, {"challenge": _CHAT, "code": code})
            if error:
                if error["error"] == "expired" or (
                    row.attempts >= 4 and re.fullmatch(r"[0-9]{6,10}", code)
                ):
                    _reset(db)
                    return "Code expired or attempts exhausted. " + _LOCKED
                return "Invalid code. Check the latest email and try again."
            _renew_chat(db, row, now, schedule)
            return "Expenses unlocked. " + _CHAT_HELP
        elif not active:
            if _chat_grant(row):
                _reset(db)
            return _LOCKED
        else:
            # A delayed update from before this unlock cannot read or write.
            if msg["date"] < row.grant_expires - _WINDOW:
                return "That message was delayed. Send it again."
            if command in ("/ledger", "/pdf", "/image", "/sheet"):
                view = current_view(db, row)
                if not view:
                    return "No Slice entries yet. Send a note first."
                _renew_chat(db, row, now, schedule)
                if command == "/ledger":
                    return view.table()
                if command == "/sheet":
                    from telegram_sheet import issue

                    return issue(db, row, now, view)
                from telegram_statement import Attachment

                return Attachment(view, command[1:])
            result = _command(db, row, raw, msg["date"], chat=True)
            if "message" not in result:
                return _CHAT_HELP
            _renew_chat(db, row, now, schedule)
            reply = result["message"]
            if "confirmation" in result:
                reply += f"\n\nSend /save {result['confirmation']} or /cancel. Nothing saved yet."
            return Table(reply) if isinstance(result["message"], Table) else reply

    from firebase_authz.oracle_email import send_email

    send_email(
        email,
        "Your InsightFlow Telegram chat code",
        f"Your Telegram expense code is {code}. It expires in five minutes. "
        "Use it only in your paired private InsightFlow bot conversation. "
        "If you did not request it, ignore this message.",
    )
    return (
        ("Previous expense session locked. " if expired else "")
        + f"Check your email and send the {len(code)}-digit code here within 5 minutes. "
        "Telegram keeps chat history. Only use a code you requested for this bot."
    )


def expense_intent(msg):
    """Classify once for both quota assignment and dispatch, before any database work."""
    if msg.get("document") or not isinstance(msg.get("text"), str):
        return None
    raw = msg["text"].strip()
    if not raw:
        return None
    if raw.casefold() in ("open my expenses", "my expenses"):
        raw = "/expenses"
    command = raw.split(maxsplit=1)[0].lower()
    export = export_command(raw)
    if export:
        command = "/" + export
    elif command in ("/ledger", "/pdf", "/image", "/sheet"):
        return raw, "invalid_export"
    elif command not in _COMMANDS and not raw.isdigit():
        if not re.search(r"\d", raw) or (
            isinstance(msg.get("reply_to_message"), dict)
            and msg["reply_to_message"].get("document")
        ):
            return None
    return raw, command


def expense_command(engine, msg, schedule, intent):
    raw, command = intent
    if command == "invalid_export":
        return "Send /ledger, /sheet, /pdf or /image on its own."
    try:
        result = _chat_action(engine, msg, raw, command, schedule)
        if command == "/sheet" and not isinstance(result, str):
            return result.send()
        return result
    except Exception:
        # Do not expose codes, database errors, mail provider details or notes.
        if command == "/lock":
            return "Lock could not be confirmed. Retry /lock."
        return (
            "Expense service unavailable. Check /balance before resending any entries."
        )
