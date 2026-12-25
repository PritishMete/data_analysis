"""Authenticated website access to personal INR records."""

import hashlib
import hmac
import json
import os
import re
import secrets
import time
from datetime import date
from uuid import UUID

import jwt
from fastapi import APIRouter, Request
from fastapi.responses import JSONResponse
from sqlalchemy import text
from starlette.concurrency import run_in_threadpool

from core.db import engine
from expense_ledgers import LEDGER_SQL, balances, ensure_topic, ledger_name, topics
from firebase_authz.oracle_email import send_email
from firebase_authz.supabase_auth import (
    AuthenticationRequired,
    verify_supabase_access_token,
)

router = APIRouter()
PATH = "/v1/authz/personal-expenses"
WINDOW = 300
TEST_WINDOW_SECONDS = 24 * 60 * 60
CODE_LENGTHS = (6, 8, 10)
LEGACY_DIGITS = 8
MAX_PAISE = 99_999_999_999


def _response(status, **payload):
    return JSONResponse(payload, status_code=status, headers={"Cache-Control": "private, no-store"})


def _digest(key):
    return hashlib.sha256(key.encode()).hexdigest()


def _expense_code(*, variable_digits: bool) -> str:
    # Old tabs accept eight digits. Only the server chooses a variable length.
    digits = secrets.choice(CODE_LENGTHS) if variable_digits else LEGACY_DIGITS
    # Keep the chosen length when redrawing a code with repeated neighbors.
    while True:
        code = str(secrets.randbelow(10**digits)).zfill(digits)
        if not re.search(r"([0-9])\1", code):
            return code


def _identity(token):
    # Validate the *same* access token before using its session ID. For legacy
    # issuers the verifier checks /auth/v1/user and returns a reduced claim set.
    claims = verify_supabase_access_token(token)
    session_id = claims.get("session_id")
    if not session_id:
        session_id = jwt.decode(token, options={"verify_signature": False}).get("session_id")
    if not session_id or not claims.get("email_verified"):
        raise AuthenticationRequired("Verified session required.")
    return str(UUID(claims["sub"])), str(UUID(session_id))


def _account(db, owner, sid):
    # Confirm the session still exists and read the authoritative email address.
    return db.execute(
        text("""
        SELECT u.email FROM auth.users u JOIN auth.sessions s ON s.user_id=u.id
        WHERE u.id=:owner AND s.id=:sid AND u.email_confirmed_at IS NOT NULL
        AND u.deleted_at IS NULL AND NOT u.is_anonymous
        AND (u.banned_until IS NULL OR u.banned_until<=now())
        AND (s.not_after IS NULL OR s.not_after>now())
        """),
        {"owner": owner, "sid": sid},
    ).scalar_one_or_none()


def _test_window(owner, email, binding, now):
    """One preselected verified account, bounded by a fixed deployment time."""
    setting = os.environ.get("INSIGHTFLOW_EXPENSE_TEST", "")
    match = re.fullmatch(r"([0-9]{10}):([0-9a-f]{64})", setting)
    if not match:
        return None
    start = int(match[1])
    until = start + TEST_WINDOW_SECONDS
    if not start <= now < until:
        return None
    identity = _digest(owner + ":" + email.strip().lower())
    if not hmac.compare_digest(identity, match[2]):
        return None
    # A test grant cannot renew as an OTP grant or survive disabling the window.
    return _digest(f"expense-test:{binding}:{start}"), until


def _open_test_session(db, owner, window, now):
    session_key, until = window
    key = secrets.token_urlsafe(32)
    db.execute(
        text("""
        INSERT INTO personal_finance.unlocks
            (owner_id,session_key,grant_hash,grant_expires,code_expires,sent_at,window_start,sends)
        VALUES (:owner,:session_key,:grant,:until,0,0,0,0)
        ON CONFLICT (owner_id) DO UPDATE SET session_key=:session_key,
          grant_hash=:grant, grant_expires=:until, code_hash=NULL, code_expires=0
        """),
        {"owner": owner, "session_key": session_key, "grant": _digest(key), "until": until},
    )
    return _response(200, grant=key, seconds=until - now, renewable=False, testing=True)


def _issue(db, owner, binding, now, digest):
    # One active challenge per owner. The conditional upsert serializes resends.
    return db.execute(
        text("""
        INSERT INTO personal_finance.unlocks AS u
           (owner_id,session_key,code_hash,code_expires,sent_at,window_start,sends)
        VALUES (:owner,:binding,:digest,:expires,:now,:now,1)
        ON CONFLICT (owner_id) DO UPDATE SET session_key=:binding,
          code_hash=:digest, code_expires=:expires, attempts=0, grant_hash=NULL,
          grant_expires=0,sent_at=:now,
          window_start=CASE WHEN u.window_start<=:cutoff THEN :now ELSE u.window_start END,
          sends=CASE WHEN u.window_start<=:cutoff THEN 1 ELSE u.sends+1 END
        WHERE u.sent_at<=:last AND (u.window_start<=:cutoff OR u.sends<5)
        RETURNING sends
    """),
        {
            "owner": owner,
            "binding": binding,
            "digest": digest,
            "expires": now + WINDOW,
            "now": now,
            "cutoff": now - 3600,
            "last": now - 60,
        },
    ).scalar_one_or_none()


def _verify(db, owner, binding, data, now):
    code, nonce = data.get("code"), data.get("challenge")
    if (
        not isinstance(code, str)
        # Allow outstanding nine-digit challenges. The digest binds the full
        # string, including leading zeros, to the exact issued challenge.
        or len(code) not in (*CODE_LENGTHS, 9)
        or not re.fullmatch(r"[0-9]+", code)
        or not isinstance(nonce, str)
        or not re.fullmatch(r"[\w-]{43}", nonce)
    ):
        return _response(400, error="invalid_code")
    row = db.execute(
        text("""
        UPDATE personal_finance.unlocks SET attempts=attempts+1
        WHERE owner_id=:owner AND session_key=:binding AND code_expires>:now
          AND attempts<5 AND code_hash IS NOT NULL
        RETURNING code_hash
    """),
        {"owner": owner, "binding": binding, "now": now},
    ).scalar_one_or_none()
    if not row or not hmac.compare_digest(row, _digest(nonce + ":" + code)):
        return _response(403, error="invalid_code")
    key = secrets.token_urlsafe(32)
    db.execute(
        text("""
        UPDATE personal_finance.unlocks SET grant_hash=:grant, grant_expires=:expires, code_hash=NULL
        WHERE owner_id=:owner AND session_key=:binding
    """),
        {"owner": owner, "binding": binding, "grant": _digest(key), "expires": now + WINDOW},
    )
    return _response(200, grant=key, seconds=WINDOW, renewable=True)


def _amount(raw, minimum=1):
    if type(raw) is not int or not minimum <= raw <= MAX_PAISE:
        raise ValueError
    return raw


def _field(raw, limit):
    if not isinstance(raw, str) or not 1 <= len(raw.strip()) <= limit or not raw.isprintable():
        raise ValueError
    return raw.strip()


def _month(data):
    key = _field(data["month"], 7)
    if not re.fullmatch(r"20[0-9]{2}-[0-9]{2}", key):
        raise ValueError
    start = date.fromisoformat(key + "-01")
    end = date(start.year + int(start.month == 12), start.month % 12 + 1, 1)
    return start, end


def _sheet(db, owner, data):
    action = data["action"]
    start, end = _month(data)
    args = {"owner": owner, "start": start, "end": end}
    selected = {}
    if action == "create_topic":
        name, _ = ensure_topic(db, owner, data["ledger"])
        selected["selected_topic"] = name
    elif action == "budget":
        db.execute(
            text("""
            INSERT INTO personal_finance.budgets (owner_id,month,paise) VALUES(:owner,:start,:paise)
            ON CONFLICT(owner_id,month) DO UPDATE SET paise=excluded.paise
        """),
            dict(**args, paise=_amount(data["paise"], 0)),
        )
    elif action in ("add", "edit", "remove"):
        args["entry"] = str(UUID(_field(data["id"], 36)))
        if action != "remove":
            occurred = date.fromisoformat(_field(data["date"], 10))
            if not start <= occurred < end or data["kind"] not in ("expense", "income"):
                raise ValueError
            args.update(
                occurred=occurred,
                kind=data["kind"],
                category=_field(data["category"], 36),
                description=_field(data["description"], 120),
                paise=_amount(data["paise"]),
            )
        if action == "add":
            # A legacy website did not have a ledger picker.
            default = "Slice" if args["category"] in {
                "Slice / Opening", "Slice / Transfer", "Slice / Spending", "Slice / Income"
            } else "Personal"
            args["ledger"] = ledger_name(data.get("ledger", default))
            result = db.execute(
                text("""
                INSERT INTO personal_finance.entries
                  (owner_id,entry_id,occurred,kind,category,description,paise,ledger)
                VALUES(:owner,:entry,:occurred,:kind,:category,:description,:paise,:ledger)
                ON CONFLICT(owner_id,entry_id) DO NOTHING
            """),
                args,
            )
        else:
            args["revision"] = _amount(data["revision"])
            if action == "edit":
                result = db.execute(
                    text("""
                  UPDATE personal_finance.entries SET occurred=:occurred,kind=:kind,category=:category,
                     description=:description,paise=:paise,revision=revision+1
                  WHERE owner_id=:owner AND entry_id=:entry AND revision=:revision
                    AND occurred>=:start AND occurred<:end
                """),
                    args,
                )
            else:
                result = db.execute(
                    text("""
                  DELETE FROM personal_finance.entries WHERE owner_id=:owner AND entry_id=:entry
                    AND revision=:revision AND occurred>=:start AND occurred<:end
                """),
                    args,
                )
        if result.rowcount != 1:
            return _response(409, error="refresh")
        if action == "add":
            ensure_topic(db, owner, args["ledger"])
    elif action != "list":
        raise ValueError
    budget = db.execute(
        text("SELECT paise FROM personal_finance.budgets WHERE owner_id=:owner AND month=:start"),
        args,
    ).scalar_one_or_none()
    rows = db.execute(
        text(f"""
        SELECT entry_id,occurred,kind,category,description,paise,revision,{LEDGER_SQL} AS book
        FROM personal_finance.entries WHERE owner_id=:owner AND occurred>=:start AND occurred<:end
        ORDER BY occurred DESC, entry_id LIMIT 5001
    """),
        args,
    )
    entries = [
        {
            "id": str(r.entry_id),
            "ledger": r.book,
            "date": str(r.occurred),
            "kind": r.kind,
            "category": r.category,
            "description": r.description,
            "paise": r.paise,
            "revision": r.revision,
        }
        for r in rows
    ]
    if len(entries) > 5000:
        raise OverflowError
    totals = balances(db, owner)
    balance = totals.get("Slice")
    shortcuts = {name: "/" + slug for name, slug in topics(db, owner, totals).items()}
    return _response(200, budget=budget or 0, entries=entries, balances=totals,
                     topics=shortcuts, **selected,
                     **({"slice_paise": balance} if balance is not None else {}))


def _dispatch(token, data):
    owner, sid = _identity(token)
    action = data["action"]
    with engine.begin() as db:
        email = _account(db, owner, sid)
        if not email:
            return _response(401, error="sign_in")
        binding = _digest(sid + ":" + email)
        now = int(time.time())
        window = _test_window(owner, email, binding, now)
        if action == "request":
            if window and data.get("accept_session") is True:
                return _open_test_session(db, owner, window, now)
            code = _expense_code(variable_digits=data.get("variable_digits") is True)
            nonce = secrets.token_urlsafe(32)
            if not _issue(db, owner, binding, now, _digest(nonce + ":" + code)):
                return _response(429, error="wait")
        elif action == "verify":
            return _verify(db, owner, binding, data, now)
        else:
            key = data.get("grant")
            if not isinstance(key, str) or len(key) != 43:
                return _response(403, error="locked")
            params = {"owner": owner, "binding": binding, "grant": _digest(key), "now": now}
            if action == "renew":
                # Only a live, matching grant can extend itself. A concurrent lock,
                # resend or new sign-in must never be undone by a delayed renewal.
                renewed = db.execute(
                    text("""
                        UPDATE personal_finance.unlocks
                        SET grant_expires = :expires
                        WHERE owner_id=:owner AND session_key=:binding
                          AND grant_hash=:grant AND grant_expires>:now
                        RETURNING 1
                    """),
                    {**params, "expires": now + WINDOW},
                ).scalar_one_or_none()
                if not renewed:
                    return _response(403, error="locked")
                return _response(200, seconds=WINDOW)
            params["test_binding"] = window[0] if window else None
            unlocked = db.execute(
                text("""
                SELECT 1 FROM personal_finance.unlocks
                WHERE owner_id=:owner AND session_key IN (:binding, :test_binding) AND grant_hash=:grant
                  AND grant_expires>:now FOR UPDATE
            """),
                params,
            ).scalar_one_or_none()
            if not unlocked:
                return _response(403, error="locked")
            if action == "lock":
                db.execute(
                    text(
                        "UPDATE personal_finance.unlocks SET grant_hash=NULL,grant_expires=0 WHERE owner_id=:owner"
                    ),
                    params,
                )
                return _response(200, locked=True)
            return _sheet(db, owner, data)
    # Do not hold the production pool connection during email delivery.
    send_email(
        email,
        "Your InsightFlow expense sheet code",
        f"Enter {code} in InsightFlow to unlock your personal expense sheet. "
        f"This {len(code)}-digit code expires in five minutes. Use the newest email "
        "and include any leading zero. Never share this code. "
        "If you did not request it, ignore this email.",
    )
    return _response(200, challenge=nonce, digits=len(code))


@router.post(PATH)
async def expenses(request: Request):
    auth = request.headers.get("authorization", "")
    if not auth.startswith("Bearer ") or not auth[7:].strip():
        return _response(401, error="sign_in")
    try:
        raw = await request.body()
        if len(raw) > 4096:
            return _response(413, error="too_large")
        data = json.loads(raw)
        if not isinstance(data, dict) or not isinstance(data.get("action"), str):
            raise TypeError
        return await run_in_threadpool(_dispatch, auth[7:].strip(), data)
    except (AuthenticationRequired, jwt.InvalidTokenError):
        return _response(401, error="sign_in")
    except (KeyError, TypeError, ValueError, RecursionError):
        return _response(400, error="invalid")
    except OverflowError:
        return _response(409, error="month_full")
    except Exception:  # noqa: BLE001 - always redact provider and database exceptions
        # Never attach provider errors, SQL arguments, codes or financial data.
        return _response(503, error="unavailable")
