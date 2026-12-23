"""Additional email unlock for the already authenticated private Telegram chat."""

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
_LOCKED = "Slice is locked. Send /unlock for a Telegram-only email code."
_UNAVAILABLE = "I couldn't access My expenses. Check your sheet before trying again."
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


def _reset(db, expires=0):
    db.execute(
        text("""
        UPDATE personal_finance.telegram_access SET code_hash=NULL,
        grant_expires=:expires, draft=NULL WHERE singleton
    """),
        {"expires": expires},
    )


def _issue(db, row, now):
    from personal_expenses import _expense_code

    restart = row.window_start <= now - 3600
    if row.sent_at > now - 60 or (not restart and row.sends >= 5):
        return None
    code = _expense_code(variable_digits=True)
    db.execute(
        text("""
        UPDATE personal_finance.telegram_access
        SET sent_at=:now, window_start=:start, sends=:sends, attempts=0,
          code_hash=:digest, grant_expires=0, draft=NULL WHERE singleton
    """),
        {
            "now": now,
            "start": now if restart else row.window_start,
            "sends": 1 if restart else row.sends + 1,
            "digest": _mac("code", row.binding, now, code).hex(),
        },
    )
    return code


def _verify(db, row, now, code):
    if not row.code_hash or row.attempts >= 5 or row.sent_at + _WINDOW <= now:
        return "No active code. Request a new one with /unlock."
    if not hmac.compare_digest(
        row.code_hash, _mac("code", row.binding, row.sent_at, code).hex()
    ):
        db.execute(
            text(
                "UPDATE personal_finance.telegram_access SET attempts=attempts+1 WHERE singleton"
            )
        )
        return "Incorrect code. Check the newest Telegram expense email."
    _reset(db, now + _WINDOW)
    return (
        "Slice unlocked for five minutes. Send /balance or paste a note. "
        "Use + for money in and - for money out. I'll ask before saving. Send /lock to finish."
    )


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
    return preview(entries, total, balance, ref)


def _dispatch(engine, command, note, sent):
    with engine.begin() as db:
        row = _access(db)
        now = int(time.time())
        if row is None:
            return "My expenses is not paired with this chat."
        if command == "/lock":
            _reset(db)
            return "Telegram expenses locked. Pending preview cleared."
        if command == "/unlock":
            code = _issue(db, row, now)
            if not code:
                return "Wait a minute between emails. Up to five codes per hour."
            email = row.email
        elif command == "/verify":
            return _verify(db, row, now, note)
        elif row.grant_expires <= now:
            if row.grant_expires:
                _reset(db)
            return _LOCKED
        elif sent < row.grant_expires - _WINDOW:
            return "Send the note again after unlocking."
        else:
            try:
                return _ledger(db, row, command, note, sent)
            except NoteError as error:
                db.execute(
                    text(
                        "UPDATE personal_finance.telegram_access SET draft=NULL WHERE singleton"
                    )
                )
                return str(error)
    # Do not keep a database transaction open while calling the mail provider.
    from firebase_authz.oracle_email import send_email

    send_email(
        email,
        "Your InsightFlow Telegram expense code",
        f"Your Telegram-only expense code is {code}. It expires in five minutes. "
        "Use it only in your own private InsightFlow bot. It cannot unlock the website. "
        "If you did not request it, ignore this message.",
    )
    return "Check your email. Send /verify followed by the code within five minutes. Only use the Telegram code."


def expense_command(engine, msg):
    raw = msg["text"].strip()
    if not raw:
        return None
    first, *rest = raw.split(maxsplit=1)
    command = first.lower()
    if command in _COMMANDS:
        note = rest[0] if rest else ""
    elif re.fullmatch(r"[0-9]{6,10}", raw):
        command, note = "/verify", raw
    elif (
        isinstance(msg.get("reply_to_message"), dict)
        and msg["reply_to_message"].get("document")
    ) or not re.search(r"\d", raw):
        return None
    else:
        command, note = "/slice", raw
    try:
        return _dispatch(engine, command, note, msg["date"])
    except Exception:  # noqa: BLE001 - keep provider details and financial data out of logs
        return _UNAVAILABLE
