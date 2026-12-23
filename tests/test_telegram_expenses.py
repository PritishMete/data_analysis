"""Synthetic data and isolated SQL only. No real chat, inbox or account."""

import json
import re
import time
from datetime import date
from pathlib import Path
from uuid import uuid4

import pytest
from sqlalchemy import text

import personal_expenses
import telegram_expenses as bot
import telegram_private
import telegram_panel
from slice_notes import NoteError, parse_note, preview
from tests.test_personal_expenses import local_db
from tests.test_telegram_private import OWNER, update


NOTE = """November 1-16
Closing opening balance
1000
Client payment 200
+ 50.27 interest
+ 17 taxi
+18 cinema
November 16-December 16
From personal fund 10+10+10
Total
1315"""


def launch(token, owner=OWNER, *, age=0):
    import hmac
    from urllib.parse import urlencode

    fields = {
        "auth_date": str(int(time.time()) - age),
        "user": json.dumps({"id": owner, "first_name": "Example"}),
        "query_id": "synthetic",
        "signature": "dummy",
    }
    body = "\n".join(f"{key}={fields[key]}" for key in sorted(fields))
    key = hmac.digest(b"WebAppData", token.encode(), "sha256")
    fields["hash"] = hmac.digest(key, body.encode(), "sha256").hex()
    return urlencode(fields)


def panel(db, **data):
    event = {
        "rawPath": telegram_panel.PATH,
        "requestContext": {"http": {"method": "POST"}},
        "headers": {
            "origin": "https://insightflow-3e8.pages.dev",
            "content-type": "application/json",
        },
        "body": json.dumps(data),
    }
    return json.loads(telegram_panel.handle(event, db)["body"])


class Client:
    """Synthetic Mini App, exercising the actual endpoint and owner binding."""

    def __init__(self, db, token, chat):
        self.db, self.token, self.chat = db, token, chat
        self.key = self.challenge = None

    def __call__(self, message, **fields):
        if fields or message == "/lock":
            return self.chat(message, **fields)
        if message == "/unlock":
            reply = panel(self.db, action="request", initData=launch(self.token))
            if "challenge" in reply:
                self.challenge = reply["challenge"]
                return "check email"
        elif message.startswith("/verify ") or message.isdigit():
            reply = panel(
                self.db,
                action="verify",
                challenge=self.challenge,
                code=message.split()[-1],
            )
            if "grant" in reply:
                self.key = reply["grant"]
                return "unlocked"
        else:
            reply = panel(self.db, action="command", text=message, grant=self.key)
        if "confirmation" in reply:
            return reply["message"] + "\n/save " + reply["confirmation"]
        return reply.get("message") or reply["error"]


@pytest.fixture
def chat(monkeypatch):
    import secrets

    db = local_db()
    owner = str(uuid4())
    settings = {"TELEGRAM_WEBHOOK_SECRET": secrets.token_urlsafe(32)}
    monkeypatch.setenv("TELEGRAM_OWNER_ID", str(OWNER))
    monkeypatch.setenv("TELEGRAM_WEBHOOK_SECRET", settings["TELEGRAM_WEBHOOK_SECRET"])
    email = "test@example.invalid"
    mail = []
    monkeypatch.setattr(
        "firebase_authz.oracle_email.send_email",
        lambda to, subject, body: mail.append(body),
    )
    ddl = (
        Path(__file__).parents[1] / "migrations/optional/telegram_expenses_v1.sql"
    ).read_text()
    with db.begin() as conn:
        conn.connection.create_function("now", 0, lambda: int(time.time()))
        conn.exec_driver_sql("ATTACH DATABASE ':memory:' AS auth")
        conn.exec_driver_sql(
            "CREATE TABLE auth.users (id text, email text, email_confirmed_at int, deleted_at int, is_anonymous int, banned_until int)"
        )
        conn.exec_driver_sql(
            "INSERT INTO auth.users VALUES(?,?,1,NULL,0,NULL)", (owner, email)
        )
        conn.exec_driver_sql(
            "CREATE TABLE api_rate_limit_buckets(bucket_key text PRIMARY KEY, window_start int, request_count int)"
        )
        conn.exec_driver_sql(
            ddl.split(";")[0].replace(
                " REFERENCES auth.users(id) ON DELETE CASCADE", ""
            )
        )
        conn.exec_driver_sql(
            "INSERT INTO personal_finance.telegram_access(singleton,owner_id,binding) VALUES(1,?,?)",
            (owner, bot.binding(owner, email)),
        )
    counter = iter(range(100))

    def send(message, **fields):
        response = telegram_private.handle(
            update(settings, next(counter), text=message, **fields), db
        )
        if not response["body"]:
            return ""
        result = json.loads(response["body"])
        assert result["protect_content"] and result["chat_id"] == OWNER
        return result["text"]

    token = secrets.token_urlsafe(32)
    monkeypatch.setenv("TELEGRAM_BOT_TOKEN", token)
    yield Client(db, token, send), mail, db, owner
    db.dispose()


def unlock(send, mail):
    assert "email" in send("/unlock")
    code = re.search(r"\b[0-9]{6,10}\b", mail[-1])[0]
    assert "unlocked" in send("/verify " + code)
    return code


def save_cmd(message):
    return re.search("/save [A-F0-9]{8}", message)[0]


def test_preview_preserves_paise_and_ranges():
    entries, total = parse_note(NOTE, date(2027, 1, 3))
    assert len(entries) == 8
    assert entries[0]["occurred"] == "2026-11-01"
    assert entries[-1]["occurred"] == "2026-11-16"
    assert sum(r["paise"] for r in entries) == 131527
    assert "₹0.27 above" in preview(entries, total, None, "1234")
    assert (
        parse_note("December 22-January 22\n-₹1,230.08 dinner", date(2027, 1, 3))[0][0][
            "paise"
        ]
        == -123008
    )


@pytest.mark.parametrize(
    "note",
    [
        "+5 bad\nmalformed",
        "-0.009 tea",
        "1+1",
        "13/3",
        "foo 13-4",
        "Total 12",
        "Opening balance 10\nOpening balance 11",
        "Tea 1\n" * 16,
        "Dec 33\n+5 credit",
        "tea 1,00",
        "1e9 rent",
        "salary 5*6",
    ],
)
def test_invalid_notes_are_not_partially_parsed(note):
    with pytest.raises(NoteError):
        parse_note(note, date(2026, 6, 1))


def test_owner_otp_preview_atomic_save_web_visibility_and_replay(chat):
    send, mail, db, owner = chat
    assert "locked" in send("/balance")
    otp = unlock(send, mail)
    assert "expired" in send(otp)
    draft = send(NOTE)
    assert "₹1,315.27" in draft and "₹0.27 above" in draft
    assert "No Slice" in send("/balance")
    with db.begin() as conn:
        assert "Client" not in conn.scalar(
            text("SELECT draft FROM personal_finance.telegram_access")
        )
    assert "Saved 8" in send(save_cmd(draft))
    assert "Nothing added" in send(save_cmd(draft))
    assert "₹1,315.27" in send("/balance")
    assert "already has entries" in send(NOTE)
    with db.begin() as conn:
        month = date.today().year - int(date.today().month < 11)
        req = {"action": "list", "month": f"{month}-11"}
        sheet = json.loads(personal_expenses._sheet(conn, owner, req).body)
        assert sheet["slice_paise"] == 131527 and len(sheet["entries"]) == 8
        assert "slice_paise" not in json.loads(
            personal_expenses._sheet(conn, str(uuid4()), req).body
        )


def test_new_note_replaces_old_and_cancellation_and_lock_clear_preview(chat):
    send, mail, db, owner = chat
    unlock(send, mail)
    ref = save_cmd(send("/income 120 refund"))
    newer = send("/expense tea 50.03")
    assert "-₹50.03" in newer
    assert "latest" in send(ref)
    assert "cleared" in send("/cancel")
    assert "Nothing added" in send(save_cmd(newer))
    assert "locked" in send("/lock")
    assert "locked" in send("/balance")


def test_reject_wrong_chat_changed_email_and_expired_grant(chat):
    send, mail, db, owner = chat
    assert not send("/unlock", chat={"id": OWNER + 1, "type": "private"})
    assert not mail
    unlock(send, mail)
    draft = send("-80 bus")
    with db.begin() as conn:
        conn.exec_driver_sql(
            "UPDATE personal_finance.telegram_access SET grant_expires=1"
        )
    assert "locked" in send(save_cmd(draft))
    with db.begin() as conn:
        assert conn.scalar(text("SELECT count(*) FROM personal_finance.entries")) == 0
        conn.exec_driver_sql("UPDATE auth.users SET email='another@example.invalid'")
    assert "unpaired" in send("/unlock")
    assert len(mail) == 1


def test_failed_attempts_resend_and_expiry(chat):
    send, mail, db, owner = chat
    send("/unlock")
    assert "wait" in send("/unlock")
    assert len(mail) == 1
    issued = re.search(r"\b\d{6,10}\b", mail[0])[0]
    for _ in range(5):
        assert "invalid_code" in send("/verify " + "1" * len(issued))
    assert "expired" in send(issued)
    assert "locked" in send("/balance")


def test_changed_balance_cannot_commit_a_stale_preview(chat):
    send, mail, db, owner = chat
    unlock(send, mail)
    draft = send("/slice +500 salary")
    with db.begin() as conn:
        bot._save(conn, owner, parse_note("-25 bus", date.today())[0])
    assert "balance changed" in send(save_cmd(draft))
    assert "-₹25.00" in send("/balance")


def test_code_expiry_and_no_forwarding_to_document_planner(chat, monkeypatch):
    send, mail, db, owner = chat
    send("/unlock")
    with db.begin() as conn:
        conn.exec_driver_sql("UPDATE personal_finance.telegram_access SET sent_at=1")
    assert "expired" in send(re.search(r"\b\d{6,10}\b", mail[0])[0])
    monkeypatch.setattr(
        telegram_private, "_answer", lambda *args: pytest.fail("sent to planner")
    )
    assert "separately" in send.chat(
        "", document={"file_id": "test"}, caption="/verify demo"
    )


def test_month_limit(chat):
    send, mail, db, owner = chat
    unlock(send, mail)
    draft = send("/slice 2026-04-09\n+10 refund\n-25 tea")
    with db.begin() as conn:
        conn.exec_driver_sql(
            """
            WITH RECURSIVE x(n) AS (VALUES(1) UNION ALL SELECT n+1 FROM x WHERE n<4999)
            INSERT INTO personal_finance.entries(owner_id, entry_id, occurred, kind, category, description, paise)
            SELECT ?, n, '2026-04-01', 'expense', 'Test', 'Sample', 1 FROM x
        """,
            (owner,),
        )
    assert "5,000" in send(save_cmd(draft))
    assert "No Slice" in send("/balance")


def test_chat_cannot_read_write_or_verify_even_when_panel_is_unlocked(chat):
    app, mail, db, _ = chat
    code = unlock(app, mail)
    for message in (
        "/unlock",
        "/verify " + code,
        "/balance",
        "-42 demo",
        "/save AAAAAAAA",
    ):
        assert "only inside" in app.chat(message)
    assert len(mail) == 1
    assert "No Slice" in app("/balance")
    assert "locked" in app.chat("/lock")
    assert panel(db, action="renew", grant=app.key) == {"error": "locked"}


def test_launch_rejects_wrong_owner_stale_tampered_and_duplicate_fields(chat):
    app, mail, db, _ = chat
    valid = launch(app.token)
    for bad in (
        launch(app.token, OWNER + 1),
        launch(app.token, age=301),
        launch(app.token, age=-60),
        valid + "&user=foo",
        valid[:-2],
        launch("unrelated"),
        None,
        "not-a-launch",
    ):
        assert panel(db, action="request", initData=bad) == {"error": "reopen"}
    assert mail == []
    assert panel(db, action="command", grant="x" * 43, text="/balance") == {
        "error": "locked"
    }


def test_renewal_expiry_and_lock_cannot_revive_preview(chat, monkeypatch):
    app, mail, db, _ = chat
    start = time.time()
    unlock(app, mail)
    ref = save_cmd(app("-75 lunch"))
    monkeypatch.setattr(time, "time", lambda: start + 190)
    assert panel(db, action="renew", grant=app.key) == {"seconds": 300}
    monkeypatch.setattr(time, "time", lambda: start + 320)
    assert "No Slice" in app("/balance")
    monkeypatch.setattr(time, "time", lambda: start + 490)
    assert panel(db, action="renew", grant=app.key) == {"error": "locked"}
    assert "locked" in app(ref)
    with db.begin() as conn:
        assert (
            conn.scalar(text("SELECT draft FROM personal_finance.telegram_access"))
            is None
        )


def test_old_grant_and_late_lock_cannot_affect_new_panel(chat, monkeypatch):
    app, mail, db, _ = chat
    start = time.time()
    unlock(app, mail)
    old = app.key
    monkeypatch.setattr(time, "time", lambda: start + 65)
    unlock(app, mail)
    for action in ("command", "lock", "renew"):
        assert panel(db, action=action, grant=old, text="/balance") == {
            "error": "locked"
        }
    assert "No Slice" in app("/balance")
    panel(db, action="lock", grant=app.key)
    assert "locked" in app("/balance")


def test_code_bound_to_challenge_and_grant_is_not_stored_plaintext(chat):
    app, mail, db, _ = chat
    app("/unlock")
    code = re.search(r"\b[0-9]{6,10}\b", mail[-1])[0]
    assert (
        panel(db, action="verify", challenge="a" * 43, code=code)["error"] == "locked"
    )
    assert app(code) == "unlocked"
    with db.begin() as conn:
        assert app.key not in conn.scalar(
            text("SELECT code_hash FROM personal_finance.telegram_access")
        )
    assert app(code) == "expired"


def test_malformed_calls_and_wrong_origin_are_rejected():
    event = {"requestContext": {"http": {"method": "POST"}}, "body": "{}"}
    assert telegram_panel.handle(event, None)["statusCode"] == 403
    event["headers"] = {
        "origin": "https://insightflow-3e8.pages.dev",
        "content-type": "application/json",
    }
    for value in ("invalid", "[]", '{"action":"unsupported"}', "x" * 25000):
        event["body"] = value
        assert telegram_panel.handle(event, None)["statusCode"] == 400


def test_panel_limit_still_allows_lock(chat):
    app, mail, db, owner = chat
    unlock(app, mail)
    for _ in range(10):
        assert "No Slice" in app("/balance")
    assert app("/balance") == "limit"
    assert "locked" in app.chat("/lock")
    assert panel(db, action="renew", grant=app.key)["error"] == "locked"


def test_resend_wait_distinguishes_short_and_hourly_blocks(chat, monkeypatch):
    app, mail, db, _ = chat
    start = int(time.time())

    def request(seconds):
        monkeypatch.setattr(time, "time", lambda: start + seconds)
        return panel(db, action="request", initData=launch(app.token))

    assert request(0)["retry_after"] == 60
    assert request(17) == {"error": "wait", "retry_after": 43, "hourly_limit": False}
    for n in (60, 120, 180):
        assert "challenge" in request(n)
    fifth = request(240)
    assert fifth["hourly_limit"] and fifth["retry_after"] == 3360
    assert request(3500) == {"error": "wait", "retry_after": 100, "hourly_limit": True}
    assert len(mail) == 5
    assert "challenge" in request(3600)


def test_resend_respects_last_minute_across_hour_boundary():
    assert bot._resend_window(3590, 0, 5, 3600) == {
        "hourly_limit": False,
        "retry_after": 50,
    }
