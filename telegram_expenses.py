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

from expense_ledgers import balances, ensure_topic, saved_category, topics
from telegram_expense_menu import guide, review, topic_menu
from telegram_ledger_routes import route_ledger
from slice_ledger import Table, export_command, from_draft, saved
from slice_notes import OPENING, SPENDING, NoteError, money, parse_note, preview, slice_state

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
        grant_expires=0, draft=NULL, query_context=NULL, active_ledger=NULL WHERE singleton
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
        SET sent_at=:now, window_start=:start, sends=:sends, attempts=0, active_ledger=NULL,
          code_hash=:digest, grant_expires=0, query_context=NULL, draft=NULL WHERE singleton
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


def _save(db, owner, entries, book="Slice"):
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
        INSERT INTO personal_finance.entries (owner_id,entry_id,occurred,kind,category,description,paise,ledger)
        VALUES (:owner,:entry,:occurred,:kind,:category,:description,:paise,:book)
    """),
        [
            dict(
                r,
                owner=owner,
                entry=str(uuid4()),
                book=r.get("split_topic", book),
                category=saved_category(r.get("split_topic", book), r["category"]),
                kind="income" if r["paise"] > 0 else "expense",
                occurred=datetime.fromisoformat(r["occurred"]).date(),
                paise=abs(r["paise"]),
            )
            for r in entries
        ],
    )


def _cipher(row):
    return Fernet(base64.urlsafe_b64encode(_mac("draft", row.binding)))


def _read_draft(row):
    return json.loads(_cipher(row).decrypt(row.draft.encode())) if row.draft else None


def current_view(db, row):
    if row.draft:
        return from_draft(_read_draft(row))
    if row.active_ledger:
        return saved(db, row.owner_id, row.active_ledger)
    books = list(balances(db, row.owner_id))
    return saved(db, row.owner_id, books[0]) if len(books) == 1 else None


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
    book = row.active_ledger or ("Personal" if chat else "Slice")
    if command in ("/balance", "/save"):
        draft = _read_draft(row)
        if chat and not row.active_ledger and draft and draft.get("auto"):
            if draft.get("needs_choice") and command == "/balance":
                return "Choose a topic with /topics before checking its balance."
            book = draft["ledger"]
        if draft and draft.get("split_states") and command == "/save":
            book = draft["ledger"]
        balance, has_opening = slice_state(db, owner, book)
    if command == "/balance":
        if balance is None:
            if row.draft:
                return f"No {book} entries saved yet. Check /ledger for the preview. Use its /save command or /cancel."
            return f"No {book} entries yet. Send an opening balance or a transaction."
        return f"{book} · {money(balance)} from your saved entries. This is not a bank feed."

    if command == "/save":
        if not draft:
            return "No pending preview. Nothing added."
        if draft.get("ledger", "Slice") != book:
            return "Ledger changed. Nothing added. Review the note again."
        if draft.get("needs_choice"):
            return "Choose a topic before saving. Use /topics or /cancel."
        if draft.get("read_only"):
            return "Read-only preview. Nothing added. Use /cancel to see saved entries."
        if not hmac.compare_digest(draft["id"].encode(), note.upper().encode()):
            return "Use the /save command from your latest preview."
        if not draft.get("split_states") and (draft["balance"] != balance or draft["opening"] != has_opening):
            raise NoteError(
                "Your balance changed. Send the note again to review the new total."
            )
        entries = draft["entries"]
        if draft.get("split_states"):
            for name, state in draft["split_states"].items():
                if list(slice_state(db, owner, name)) != state:
                    raise NoteError("Balance changed. Review the purchase again.")
            _save(db, owner, entries, book)
            for name in draft["split_states"]:
                ensure_topic(db, owner, name)
            db.execute(text("UPDATE personal_finance.telegram_access SET draft=NULL WHERE singleton"))
            return f"Saved {len(entries)} entries to My expenses. " + " · ".join(draft["split_states"])
        _save(db, owner, entries, book)
        _, slug = ensure_topic(db, owner, book)
        db.execute(
            text(
                "UPDATE personal_finance.telegram_access SET draft=NULL WHERE singleton"
            )
        )
        message = f"Saved {len(entries)} entries to My expenses. {book} balance {money(slice_state(db, owner, book)[0])}."
        if chat:
            if draft.get("auto"):
                message += f" Use /{slug} to select this topic."
            message += "\n/ledger for daily balances · /sheet for a one-use link · /pdf or /image for a copy."
        return message

    if command in ("/expense", "/income"):
        if len(note.splitlines()) != 1 or re.search(r"[+-]", note):
            raise NoteError(
                "Use /expense 80 lunch or /income 500 refund. For multiple lines send a note."
            )
        sign = "-" if command == "/expense" else "+"
        if re.match(r"^(?:₹|\d|INR |Rs\.? )", note, re.I):
            note = sign + note
        else:
            note = re.sub(r" (?=[₹\d])", " " + sign, note, count=1)
            if sign not in note:
                raise NoteError("Use /expense 80 lunch or /income 500 refund.")
    entries, total = parse_note(note, datetime.fromtimestamp(sent, _IST).date())
    automatic = (chat and not row.active_ledger and total is None and len(entries) == 1
                 and entries[0]["category"] == SPENDING and entries[0]["paise"] < 0)
    intro = ""
    choices = []
    if automatic:
        from expense_classifier import suggest

        proposed, choices = suggest(db, owner, entries[0]["description"])
        book = proposed or "Personal"
        intro = "Suggested topic" if proposed else "Topic unclear. Default"
    return _preview(db, row, book, entries, total, chat=chat, intro=intro,
                    choices=choices, needs_choice=len(choices) > 1)


def _preview(db, row, book, entries, total, *, chat, intro="", choices=(), needs_choice=False):
    balance, has_opening = slice_state(db, row.owner_id, book)
    read_only = entries[0]["category"] == OPENING and balance is not None
    if read_only and not chat:
        raise NoteError(
            f"{book} already has entries. Remove the opening balance to avoid counting it twice."
        )
    ref = secrets.token_hex(4).upper()
    details = {
        "id": ref,
        "ledger": book,
        "auto": bool(intro),
        "choices": list(choices),
        "needs_choice": needs_choice,
        "entries": entries,
        "balance": balance,
        "opening": has_opening,
        "total": total,
        "read_only": read_only,
    }
    if needs_choice:
        parts = re.split(r"\s+(?:and|&)\s+", entries[0]["description"], flags=re.I)
        if len(parts) == len(choices):
            details["parts"] = parts
    _store_preview(db, row, details)
    if needs_choice:
        entry = entries[0]
        message = (f"Topic unclear · {money(abs(entry['paise']))} for {entry['description']}\n"
                   + (_split_question(details) if details.get("parts") else "")
                   + "Choose one topic for the full amount · " + " or ".join(choices)
                   + "\n/topics for other options. Nothing saved yet.")
        return {"message": review(message, details)}
    if chat and (len(entries) > 1 or read_only):
        table = from_draft(details).table()
        if read_only:
            return Table(
                f"{table}\n\n{book} already has entries. Read-only preview to avoid a second opening. /cancel returns to saved entries."
            )
        return {
            "message": Table(
                f"{table}\nCheck dates and signs. Ranges use the first day."
            ),
            "confirmation": ref,
        }
    message = preview(entries, total, balance, book=book)
    if intro:
        message = f"{intro} · {message}"
        if choices:
            message += "\nOther options · " + " or ".join(choices)
        message += "\n/topics for your list or /use Name to change this topic."
    return {"message": message, "confirmation": ref, "choices": details["choices"]}


def _store_preview(db, row, details):
    draft = _cipher(row).encrypt(json.dumps(details).encode()).decode()
    db.execute(
        text(
            "UPDATE personal_finance.telegram_access SET draft=:draft WHERE singleton"
        ),
        {"draft": draft},
    )


def _split_question(draft):
    return ("How much for " + " and how much for ".join(draft["parts"])
            + "? Reply with amounts in that order, separated by commas, or label each amount.\n")


def _split_reply(db, row, draft, raw):
    parts = draft["parts"]
    original = draft["entries"][0]
    total = -original["paise"]
    hint = f"Enter positive amounts totaling {money(total)}. " + _split_question(draft)
    labels = "|".join(re.escape(part) for part in sorted(parts, key=len, reverse=True))
    amount = r"(?:₹|Rs\.?|INR)?\s*([0-9]{1,12}(?:\.[0-9]{1,2})?)"
    sep = r"(?:\s*(?:,|&|\+|\band\b)\s*|\s+)"
    for order, pattern in (("label", rf"({labels})\s*[:=]?\s*{amount}"),
                           ("value", rf"{amount}\s*(?:for\s+)?({labels})"),
                           ("plain", amount)):
        match = re.fullmatch(sep.join([pattern] * len(parts)), raw, re.I)
        if match:
            break
    else:
        return hint
    values = match.groups()
    if order != "plain":
        pairs = zip(values[::2], values[1::2])
        named = {label.casefold(): value for label, value in
                 (pairs if order == "label" else ((b, a) for a, b in pairs))}
        values = [named.get(part.casefold()) for part in parts]
        if not all(values):
            return hint
    amounts = [int(v.partition(".")[0]) * 100 + int(v.partition(".")[2].ljust(2, "0"))
               for v in values]
    if min(amounts) <= 0 or sum(amounts) != total:
        return f"That adds up to {money(sum(amounts))}. " + hint
    entries = [dict(original, description=part, paise=-value, split_topic=name)
               for part, value, name in zip(parts, amounts, draft["choices"])]
    states = {name: list(slice_state(db, row.owner_id, name)) for name in draft["choices"]}
    ref = secrets.token_hex(4).upper()
    _store_preview(db, row, dict(draft, id=ref, entries=entries, split_states=states,
                                  auto=False, needs_choice=False, ledger="Split", choices=[]))
    lines = [f"{e['description']} · {e['split_topic']} · {money(e['paise'])}" for e in entries]
    return _chat_reply({"message": "\n".join(["Review split", *lines, f"Total {money(total)}"]),
                        "confirmation": ref})


def _command(db, row, raw, now, *, chat=False):
    if not isinstance(raw, str) or not raw.strip() or len(raw) > 4096:
        return {"error": "invalid"}
    first, *rest = raw.strip().split(maxsplit=1)
    command = first.lower()
    if command in {"/balance", "/cancel", "/save", "/expense", "/income", "/slice", "/note"}:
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
    "See /help for commands and /topics for your topics. "
    "Send -80 lunch for a topic suggestion. Use /use Name to choose a topic, "
    "/use alone to resume suggestions or /ledgers for balances. Review before saving. "
    "Use /ledger for daily balances, /sheet for a temporary link or /pdf and /image for copies that stay in chat. "
    "Send /lock to end access now."
)


def _test_deadline(row, now):
    """An independently enabled, fixed exception for the paired website tester."""
    from personal_expenses import _test_window

    flag = os.environ.get("INSIGHTFLOW_TELEGRAM_TEST", "")
    if not flag or not hmac.compare_digest(
        flag.encode(), os.environ.get("INSIGHTFLOW_EXPENSE_TEST", "").encode()
    ):
        return None
    window = _test_window(str(row.owner_id), row.email, row.binding, now)
    return window[1] if window else None


def _test_digest(row, verified, deadline):
    digest = _mac("chat-test", row.binding, row.sent_at, verified, deadline).hex()
    return f"chat:test:{verified}:{digest}"


def _test_start(row):
    match = re.fullmatch(r"chat:test:(\d{10}):[a-f0-9]{64}", row.code_hash or "")
    return int(match[1]) if match else None


def _help(deadline=None):
    if deadline:
        until = datetime.fromtimestamp(deadline, _IST).strftime("%d %b, %I:%M %p IST")
        return f"Testing until {until}. Idle lock paused. " + _CHAT_HELP
    return "I lock after 5 minutes without an expense command. " + _CHAT_HELP


def _chat_digest(row, deadline):
    return "chat:" + _mac("chat-grant", row.binding, row.sent_at, deadline).hex()


def _renew_chat(db, row, now, schedule, *, verified=False):
    if not verified and _test_start(row):
        return
    cutoff = _test_deadline(row, now) if verified else None
    if cutoff:
        # The ordinary AWS timer waits exactly 300 seconds. A test grant has
        # a fixed deadline instead, enforced on every request including sheets.
        db.execute(text("""UPDATE personal_finance.telegram_access
                       SET grant_expires=:deadline, code_hash=:digest WHERE singleton"""),
                   {"deadline": cutoff, "digest": _test_digest(row, now, cutoff)})
        return cutoff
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
    verified = _test_start(row)
    if verified:
        now = int(time.time())
        return (verified <= now < row.grant_expires
                and _test_deadline(row, now) == row.grant_expires
                and hmac.compare_digest(row.code_hash, _test_digest(row, verified, row.grant_expires)))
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


def _summary(db, row):
    totals = balances(db, row.owner_id)
    shortcuts = topics(db, row.owner_id, totals)
    lines = ["My ledgers"]
    if not totals:
        lines.append("No saved entries yet.")
    for name, slug in shortcuts.items():
        amount = money(totals[name]) if name in totals else "No entries"
        lines.append(f"/{slug}  {name} · {amount}")
    if row.draft:
        lines.append("Your preview is unsaved. Use its /save command or /cancel.")
    lines.append("Choose a shortcut or send /use followed by a new topic name.")
    return "\n".join(lines)[:3000]


def _select(db, row, name):
    db.execute(text("""UPDATE personal_finance.telegram_access SET active_ledger=:book, query_context=NULL
                       WHERE singleton AND owner_id=:owner"""), {"book": name, "owner": row.owner_id})
    return _access(db)


def _chat_reply(result):
    reply = result["message"]
    if "confirmation" in result:
        reply += f"\n\nSend /save {result['confirmation']} or /cancel. Nothing saved yet."
    if result.get("choices"):
        return review(reply, result)
    return Table(reply) if isinstance(result["message"], Table) else reply


def _pending(row):
    draft = _read_draft(row)
    if draft.get("needs_choice"):
        return "Choose a topic with /topics or /cancel before switching."
    name = row.active_ledger or draft["ledger"]
    return f"Pending {name} preview. Save it or /cancel before switching ledgers."


def _chat_action(engine, msg, raw, command, schedule, book=None):
    with engine.begin() as db:
        row = _access(db)
        now = int(time.time())
        if not row:
            return "My expenses is not paired with this chat."
        if command == "/lock":
            _reset(db)
            return "Expenses locked. Pending preview cleared. Send /expenses to unlock."
        active = _chat_grant(row) and now < row.grant_expires
        test_start = _test_start(row)
        if test_start and not active and command not in ("/expenses", "/unlock"):
            _reset(db)
            return "Testing ended. " + _LOCKED
        if command in ("/expenses", "/unlock"):
            if active:
                _renew_chat(db, row, now, schedule)
                return "Expenses are unlocked. " + _help(row.grant_expires if test_start else None)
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
            cutoff = _renew_chat(db, row, now, schedule, verified=True)
            return "Expenses unlocked. " + _help(cutoff)
        elif not active:
            if _chat_grant(row):
                _reset(db)
            return _LOCKED
        else:
            # A delayed update from before this unlock cannot read or write.
            if msg["date"] < (test_start or row.grant_expires - _WINDOW):
                return "That message was delayed. Send it again."
            if command == "ledger_question":
                from telegram_questions import answer

                from telegram_conversation_memory import remember_question

                reply = answer(db, row, raw)
                remember_question(db, row, raw)
                refreshed = int(time.time())
                if refreshed >= row.grant_expires:
                    _reset(db)
                    return _LOCKED
                _renew_chat(db, row, refreshed, schedule)
                return reply
            if row.draft and command not in ("/cancel", "/topics", "/save"):
                pending = _read_draft(row)
                if pending.get("split_states"):
                    return f"Review the split above. Send /save {pending['id']} or /cancel."
                if (pending.get("parts") and not raw.startswith("/") and command != "choose_topic"
                        and not re.match(r"^[+-]\d+\s+[a-zA-Z]+$", raw)):
                    if len(raw) > 500:
                        return _split_question(pending)
                    _renew_chat(db, row, now, schedule)
                    return _split_reply(db, row, pending, raw)
            if command == "/topics":
                draft = _read_draft(row)
                page = int(raw.split()[1]) if " " in raw else 1
                _renew_chat(db, row, now, schedule)
                return topic_menu(topics(db, row.owner_id), row.active_ledger, draft, page)
            if command == "choose_topic":
                draft = _read_draft(row)
                book = raw.split(" ", 1)[1]
                if not draft or not draft.get("auto") or book not in draft.get("choices", []):
                    return "That option is unavailable. See /topics for the current choices."
                command = "/use"
            if command == "invalid_ledger":
                return "Send /use followed by your topic. Names start with a letter and allow up to 24 letters, numbers, spaces or hyphens."
            if command == "resume_auto":
                if row.draft:
                    return _pending(row)
                row = _select(db, row, None)
                _renew_chat(db, row, now, schedule)
                return "Automatic topics on. Send a purchase like -80 lunch."
            if book:
                names = topics(db, row.owner_id)
                aliases = {slug: name for name, slug in names.items()}
                if book.startswith("/"):
                    slug = book[1:]
                    book = aliases.get(slug)
                    if not book:
                        if slug in {"menu", "commands", "triggers"} and raw == "/use":
                            return guide()
                        if row.draft:
                            return _pending(row)
                        # Unknown shortcuts must never post to the previous topic.
                        return "No such shortcut in your ledgers. Use /ledgers or create a topic with /use Name."
                elif command != "/use" and book not in names:
                    book = aliases.get(book.lower().replace(" ", "_"), book)
            if command == "/ledgers" or (command == "/balance" and not book and not row.active_ledger and not row.draft):
                _renew_chat(db, row, now, schedule)
                return _summary(db, row)
            exports = ("/ledger", "/pdf", "/image", "/sheet")
            if book and book != row.active_ledger:
                if row.draft:
                    if command == "/use" and not row.active_ledger:
                        draft = _read_draft(row)
                        if draft.get("auto"):
                            # A correction is a new review, never an implicit save or pin.
                            result = _preview(db, row, book, draft["entries"], None,
                                              chat=True, intro="Updated topic")
                            _renew_chat(db, row, now, schedule)
                            return _chat_reply(result)
                    return _pending(row)
                row = _select(db, row, book)
            if command == "/use":
                _renew_chat(db, row, now, schedule)
                _, slug = ensure_topic(db, row.owner_id, book)
                return f"Using {book}. Your shortcut is /{slug}. Send a note, /balance or /ledger."
            if command in exports:
                if row.draft and _read_draft(row).get("needs_choice"):
                    return "Choose a topic with /topics before exporting this preview."
                view = current_view(db, row)
                if not view:
                    _renew_chat(db, row, now, schedule)
                    if not row.active_ledger:
                        return _summary(db, row)
                    return f"No {row.active_ledger} entries yet. Send a note first."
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
            return _chat_reply(result)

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
    from telegram_context import follow
    from telegram_questions import question

    export = export_command(raw)
    if not export and not (msg.get("reply_to_message") or {}).get("document") and (question(raw) or follow(raw)):
        return raw, "ledger_question"
    if not export:
        named = route_ledger(raw)
        if named:
            return named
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
    raw, command, *selected = intent
    if command == "invalid_export":
        return "Send /ledger, /sheet, /pdf or /image on its own."
    try:
        result = _chat_action(engine, msg, raw, command, schedule, *selected)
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
