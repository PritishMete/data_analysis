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
import telegram_timer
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
        conn.exec_driver_sql("ALTER TABLE personal_finance.telegram_access ADD COLUMN query_context text")
        conn.exec_driver_sql(
            "ALTER TABLE personal_finance.telegram_access ADD COLUMN active_ledger text"
        )
        conn.exec_driver_sql(
            "INSERT INTO personal_finance.telegram_access(singleton,owner_id,binding) VALUES(1,?,?)",
            (owner, bot.binding(owner, email)),
        )
    counter = iter(range(200))
    deadlines = []

    def send(message, **fields):
        response = telegram_private.handle(
            update(settings, next(counter), text=message, **fields),
            db,
            schedule=send.schedule,
        )
        if not response["body"]:
            return ""
        result = json.loads(response["body"])
        assert result["protect_content"] and result["chat_id"] == OWNER
        send.keyboard = result.get("reply_markup", {}).get("keyboard", [])
        return result["text"]

    send.schedule = deadlines.append
    send.deadlines = deadlines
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


def test_chat_cannot_use_a_panel_grant(chat):
    app, mail, db, _ = chat
    code = unlock(app, mail)
    for message in (
        "/verify " + code,
        "/balance",
        "-42 demo",
        "/save AAAAAAAA",
    ):
        assert "locked" in app.chat(message)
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


def test_chat_end_to_end_without_panel(chat, monkeypatch):
    app, mail, db, owner = chat
    send = app.chat
    monkeypatch.setattr(telegram_private, "_answer", lambda *_: pytest.fail("planner"))
    code = unlock(send, mail)
    assert "private" in mail[0] and "panel" not in mail[0]
    assert "Already unlocked" in send(code)
    draft = send(NOTE)
    assert "₹1,315.27" in draft and "Nothing saved yet" in draft
    assert "No Personal" in send("/balance")
    assert "Saved 8" in send(save_cmd(draft))
    assert "Nothing added" in send(save_cmd(draft))
    assert "₹1,315.27" in send("/balance")
    assert "locked" in send("/lock")
    assert "locked" in send("/balance")
    with db.begin() as conn:
        assert conn.execute(
            text("SELECT DISTINCT owner_id FROM personal_finance.entries")
        ).scalars().all() == [owner]


def test_chat_wrong_code_attempts_and_cooldown(chat):
    app, mail, _, _ = chat
    send = app.chat
    assert "email" in send("/expenses")
    assert "Wait" in send("/expenses")
    code = re.search(r"\b[0-9]{6,10}\b", mail[0])[0]
    assert len(mail) == 1
    for _ in range(4):
        assert "Invalid code" in send("111111")
    assert "attempts exhausted" in send("111111")
    assert "locked" in send(code)
    assert not send.deadlines


def test_chat_otp_cannot_reach_planner_or_panel(chat, monkeypatch):
    app, mail, db, _ = chat
    send = app.chat
    monkeypatch.setattr(telegram_private, "_answer", lambda *_: pytest.fail("planner"))
    assert "email" in send("/expenses")
    code = re.search(r"\b[0-9]{6,10}\b", mail[-1])[0]
    assert panel(
        db, action="verify", challenge=bot._capability("challenge"), code=code
    ) == {"error": "locked"}
    assert not send(code, forward_origin={})
    assert not send(code, chat={"type": "group", "id": OWNER})
    assert "unlocked" in send(code)
    assert panel(db, action="request", initData=launch(app.token)) == {
        "error": "locked"
    }
    assert "No saved entries" in send("/balance")
    assert "locked" in send("/lock")
    assert "locked" in send(code)


def test_chat_timeout_renews_supersedes_clears_and_notifies_once(chat, monkeypatch):
    app, mail, db, _ = chat
    send = app.chat
    start = int(time.time())
    now = start
    monkeypatch.setattr(time, "time", lambda: now)
    notices = []
    monkeypatch.setattr(telegram_timer, "_notify", lambda: notices.append(True))
    unlock(send, mail)
    now += 270
    assert "Nothing saved" in send("/expense 51 tea")
    assert send.deadlines == [start + 300, start + 570]
    now += 30
    assert telegram_timer.expire(db, send.deadlines[0])["status"] == "superseded"
    assert not notices
    now += 25
    assert "No Food" in send("/balance")
    assert send.deadlines[-1] == now + 300
    with pytest.raises(RuntimeError):
        telegram_timer.expire(db, send.deadlines[-1])
    now += 300
    assert telegram_timer.expire(db, send.deadlines[-1])["status"] == "locked_notified"
    assert telegram_timer.expire(db, send.deadlines[-1])["status"] == "superseded"
    assert notices == [True]
    assert "locked" in send("/balance")
    with db.begin() as conn:
        assert tuple(
            conn.execute(
                text(
                    "SELECT grant_expires,code_hash,draft FROM personal_finance.telegram_access"
                )
            ).one()
        ) == (0, None, None)


def test_chat_manual_lock_cancels_notice_even_at_limit(chat, monkeypatch):
    app, mail, db, _ = chat
    send = app.chat
    monkeypatch.setattr(telegram_timer, "_notify", lambda: pytest.fail("extra notice"))
    unlock(send, mail)
    for _ in range(28):
        assert "No saved entries" in send("/balance")
    assert "expense chat limit reached" in send("/balance")
    assert "CSV" in send("/start")
    assert "locked" in send("/lock")
    assert telegram_timer.expire(db, send.deadlines[-1])["status"] == "superseded"


def test_chat_late_timer_never_allows_expired_save(chat, monkeypatch):
    app, mail, db, _ = chat
    send = app.chat
    unlock(send, mail)
    draft = send("-90 taxi")
    now = send.deadlines[-1]
    monkeypatch.setattr(time, "time", lambda: now)
    assert "locked" in send(save_cmd(draft))
    with db.begin() as conn:
        assert conn.scalar(text("SELECT count(*) FROM personal_finance.entries")) == 0


def test_timer_error_rolls_back_grant_or_save(chat, monkeypatch):
    app, mail, db, _ = chat
    send = app.chat

    def unavailable(_):
        raise RuntimeError("synthetic")

    send.schedule = unavailable
    assert "email" in send("/expenses")
    code = re.search(r"\b[0-9]{6,10}\b", mail[-1])[0]
    assert "unavailable" in send(code)
    assert "locked" in send("/balance")
    send.schedule = send.deadlines.append
    assert "unlocked" in send(code)
    draft = send("-90 taxi")
    now = int(time.time()) + 10
    monkeypatch.setattr(time, "time", lambda: now)
    send.schedule = unavailable
    assert "unavailable" in send(save_cmd(draft))
    with db.begin() as conn:
        assert conn.scalar(text("SELECT count(*) FROM personal_finance.entries")) == 0


def test_chat_transport_error_still_locks_no_private_data(chat, monkeypatch, caplog):
    app, mail, db, _ = chat
    send = app.chat
    unlock(send, mail)
    now = send.deadlines[-1]
    monkeypatch.setattr(time, "time", lambda: now)

    def fail():
        raise TimeoutError("private-value")

    monkeypatch.setattr(telegram_timer, "_notify", fail)
    assert telegram_timer.expire(db, now)["status"] == "locked_delivery_unconfirmed"
    assert "private-value" not in caplog.text
    assert "locked" in send("/balance")


SPOKEN = (
    "Okay, I got it. As I told that 1,090 was the opening balance. "
    "1200, sorry, 1,080 was the opening balance. 1,500 I got from Client. "
    "Then 40.53 from interest. And three transactions of 10, total 30 for my personal expenses. "
    "75 movie, 35, all total other spends, and it makes total 2,780.6. "
    "Okay, the opening balance was actually 1,100.10. So total 2,780.63."
)


def test_prose_corrected_amounts_and_spending():
    from slice_notes import OPENING, SPENDING

    items, stated = parse_note(SPOKEN, date.today())
    assert [r["paise"] for r in items] == [
        110010,
        150000,
        4053,
        -1000,
        -1000,
        -1000,
        -7500,
        -3500,
    ]
    assert stated == 278063 and items[0]["category"] == OPENING
    assert all(r["category"] == SPENDING for r in items[-5:])
    assert sum(r["paise"] for r in items) == 250063
    with pytest.raises(NoteError):
        parse_note(SPOKEN.replace("total 30", "total 60"), date.today())
    with pytest.raises(NoteError):
        parse_note(SPOKEN + " Something unclear with 30 and 50.", date.today())
    items, _ = parse_note(
        "Opening balance 500\n+14 movie\n+25 all spends\nFrom personal fund 1+1+1\nTotal 464",
        date.today(),
    )
    assert [r["paise"] for r in items] == [50000, -1400, -2500, 100, 100, 100]
    assert parse_note("+25 movie", date.today())[0][0]["paise"] == 2500


def test_chat_corrected_statement_and_read_only_guard(chat):
    app, mail, db, _ = chat
    send = app.chat
    unlock(send, mail)
    reply = send(SPOKEN)
    assert "₹2,780.63" in reply and "₹2,500.63" in reply and "₹140.00" in reply
    assert "₹280.00" in reply and "₹1,540.53" in reply
    assert "Saved 8" in send(save_cmd(reply))
    assert "Saved entries" in send("Show me the ledger")
    again = send(SPOKEN)
    assert "Read-only" in again and "/save" not in again
    assert "Nothing added" in send("/save ABCD1234")
    assert "Preview" in send("/ledger")
    with db.begin() as conn:
        assert conn.scalar(text("SELECT COUNT(*) FROM personal_finance.entries")) == 8


@pytest.mark.parametrize(
    ("request_text", "kind"),
    [
        ("show me the seat", "sheet"),
        ("Please show me my sheet", "sheet"),
        ("send me a pdf", "pdf"),
        ("give me an image", "image"),
        ("show the ledger as a PDF", "pdf"),
        ("/image", "image"),
        ("show my table", "ledger"),
        ("sheet 50", None),
        ("loan 80", None),
    ],
)
def test_export_requests(request_text, kind):
    from slice_ledger import export_command

    assert export_command(request_text) == kind


def invite_sheet(chat):
    app, mail, db, _ = chat
    send = app.chat
    unlock(send, mail)
    send(SPOKEN)
    link = send("show me the sheet")
    assert "Read-only" in link and len(mail) == 2
    code = re.search(r"\b[0-9]{6,10}\b", mail[-1])[0]
    assert "2,500" not in mail[-1] and "Client" not in link
    return link.split("#")[-1], code


def redeem(db, token, code, origin=None):
    import telegram_sheet as sheet

    return sheet.handle(
        {
            "rawPath": sheet.PATH,
            "requestContext": {"http": {"method": "POST"}},
            "headers": {
                "origin": origin or sheet.ORIGIN,
                "content-type": "application/json",
            },
            "body": json.dumps({"token": token, "code": code}),
        },
        db,
    )


def test_sheet_needs_own_code_and_is_single_use(chat):
    import telegram_sheet as sheet

    app, mail, db, _ = chat
    token, code = invite_sheet(chat)
    html = sheet.handle(
        {"rawPath": sheet.PATH, "requestContext": {"http": {"method": "GET"}}}, None
    )
    assert "no-store" in html["headers"]["Cache-Control"]
    assert "frame-ancestors 'none'" in html["headers"]["Content-Security-Policy"]
    assert "Client" not in html["body"] and token not in html["body"]
    assert "Wait " in app.chat("/sheet")
    assert redeem(db, token, code, "https://elsewhere.invalid")["statusCode"] == 403
    assert redeem(db, token + "0", code)["statusCode"] == 403
    assert (
        redeem(db, token, "123456" if code != "123456" else "654321")["statusCode"]
        == 403
    )
    result = redeem(db, token, code)
    assert result["statusCode"] == 200
    data = json.loads(result["body"])
    assert data["rows"][-1][-1] == "₹2,500.63" and len(data["rows"]) == 8
    assert redeem(db, token, code)["statusCode"] == 403
    assert "No Personal" in app.chat("/balance")


@pytest.mark.parametrize(
    "case", ["lock", "changed", "expired", "attempts", "banned", "reissued"]
)
def test_sheet_revocation(chat, case, monkeypatch):
    app, mail, db, _ = chat
    token, code = invite_sheet(chat)
    now = int(time.time())
    if case == "lock":
        app.chat("/lock")
    if case == "changed":
        app.chat("-35 lunch")
    if case == "expired":
        monkeypatch.setattr(time, "time", lambda: now + 195)
        assert "Preview" in app.chat("/ledger")
        monkeypatch.setattr(time, "time", lambda: now + 301)
    if case == "reissued":
        monkeypatch.setattr(time, "time", lambda: now + 65)
        assert "Read-only" in app.chat("/sheet")
    if case == "attempts":
        for _ in range(5):
            assert (
                redeem(db, token, "123456" if code != "123456" else "654321")[
                    "statusCode"
                ]
                == 403
            )
    if case == "banned":
        with db.begin() as conn:
            conn.exec_driver_sql("UPDATE auth.users SET is_anonymous=1")
    assert redeem(db, token, code)["statusCode"] == 403


def test_locked_exports_do_not_call_services(chat, monkeypatch):
    import telegram_statement

    app, mail, _, _ = chat
    monkeypatch.setattr(
        telegram_statement, "deliver", lambda *_: pytest.fail("delivery")
    )
    monkeypatch.setattr(telegram_private, "_answer", lambda *_: pytest.fail("planner"))
    for request in ("/pdf", "/image", "/sheet", "/ledger", "send me a pdf"):
        assert "locked" in app.chat(request)
    assert not mail


def test_owner_exports_private_attachments(chat, monkeypatch):
    import struct
    import zlib
    import telegram_statement as statement

    app, mail, db, _ = chat
    send = app.chat
    unlock(send, mail)
    send(SPOKEN)
    calls = []

    class Stub:
        status = 200

        def __init__(self, host, timeout):
            assert host == "api.telegram.org" and timeout <= 10

        def request(self, method, path, body, headers):
            calls.append((path.split("/")[-1], body))

        def getresponse(self):
            return self

        def read(self, n):
            return b'{"ok":true}'

        def close(self):
            pass

    monkeypatch.setattr(statement.http.client, "HTTPSConnection", Stub)
    assert send("/pdf") == send("Give me an image") == ""
    assert [c[0] for c in calls] == ["sendDocument", "sendPhoto"]
    for _, body in calls:
        assert b'name="protect_content"\r\n\r\ntrue' in body
        assert b'name="disable_notification"\r\n\r\ntrue' in body
        assert f'name="chat_id"\r\n\r\n{OWNER}'.encode() in body
    assert b"%PDF-" in calls[0][1]
    png = calls[1][1].split(b"image/png\r\n\r\n")[1]
    assert png.startswith(b"\x89PNG\r\n\x1a\n")
    w, h = struct.unpack(">II", png[16:24])
    assert w == 1240 and len(zlib.decompress(png[41:])) == h * (1 + 3 * w)
    monkeypatch.setattr(
        statement, "render", lambda *_: (_ for _ in ()).throw(RuntimeError("secret"))
    )
    assert "Could not confirm" in send("/pdf")
    assert len(calls) == 2


def test_saved_export_owner_only_carry_and_page_limit(chat):
    import slice_ledger
    from telegram_statement import Attachment, render

    app, mail, db, owner = chat
    with db.begin() as conn:
        bot._save(conn, str(uuid4()), parse_note("+900 other", date.today())[0])
        assert slice_ledger.saved(conn, owner) is None
        bot._save(conn, owner, parse_note("+5 example", date.today())[0] * 35)
        view = slice_ledger.saved(conn, owner)
    assert view.carry == 2500 and len(view.entries) == 30
    assert "other" not in view.table() and view.data()["rows"][-1][-1] == "₹175.00"
    import pypdfium2 as pdfium

    with pdfium.PdfDocument(render(Attachment(view, "pdf"))) as report:
        assert len(report) == 2


def test_more_spoken_variants_and_exports():
    from slice_ledger import export_command

    items, stated = parse_note(
        "My opening balance was 950, sorry, 900.\nI got 200 from Client, plus 20.50 interest. I spent 50 on coffee and 10 on lunch. Total 1060.50.",
        date.today(),
    )
    assert stated == 106050 and sum(r["paise"] for r in items) == stated
    assert (
        len(parse_note("Three payments of 20 each for travel.", date.today())[0]) == 3
    )
    assert export_command("I want PDF") == "pdf"
    assert export_command("Can you send me an image of my ledger?") == "image"


def test_export_command_must_not_swallow_a_purchase(chat):
    app, mail, _, _ = chat
    unlock(app.chat, mail)
    assert "-₹12.00" in app.chat("sheet 12")
    assert len(mail) == 1
    assert "on its own" in app.chat("/sheet 12")
    assert "on its own" in app.chat("/image -5 tea")


def test_sheet_cannot_unlock_chat_or_open_during_a_new_session(chat, monkeypatch):
    app, mail, db, _ = chat
    token, code = invite_sheet(chat)
    app.chat("/lock")
    assert "locked" in app.chat(code)
    now = int(time.time())
    monkeypatch.setattr(time, "time", lambda: now + 65)
    unlock(app.chat, mail)
    assert "Preview" in app.chat(SPOKEN)
    assert redeem(db, token, code)["statusCode"] == 403


def test_table_formatting_length_is_utf16():
    from slice_ledger import Table

    body = Table("Date  🌱  Tea\n\n/sheet   /pdf   /image")
    result = json.loads(telegram_private._reply(200, OWNER, body)["body"])
    assert result["entities"] == [
        dict(type="pre", offset=0, length=len("Date  🌱  Tea") + 1)
    ]


def test_daily_debit_credit_balances_and_consecutive_closes():
    from slice_ledger import Ledger
    from telegram_statement import Attachment, render
    import pypdfium2 as pdfium

    entries, total = parse_note(
        "2026-03-01\nOpening balance 950.15\n+100 Client\n-50 snack\n"
        "2026-03-03\nTransfer in 25\nTransfer out 15\n-55.10 taxi\nTotal 955.05",
        date.today(),
    )
    ledger = Ledger("Preview", entries, 0, total)
    data = ledger.data()
    assert data["day_ends"] == [2, 5]
    assert data["rows"][0][3:] == ["", "", "₹950.15"]
    assert data["rows"][1][3:] == ["", "₹100.00", "₹1,050.15"]
    assert data["rows"][2][3:] == ["₹50.00", "", "₹1,000.15"]
    assert data["rows"][3][3:] == ["", "₹25.00", "₹1,025.15"]
    assert data["rows"][4][3:] == ["₹15.00", "", "₹1,010.15"]
    assert data["rows"][5][3:] == ["₹55.10", "", "₹955.05"]
    assert dict(data["summary"])["Closing balance"] == "₹955.05"
    assert ledger.table().count("Day close") == 2
    with pdfium.PdfDocument(render(Attachment(ledger, "pdf"))) as report:
        page = report[0]
        txt = page.get_textpage().get_text_bounded()
        assert "DEBIT" in txt and "CREDIT" in txt
        assert txt.count("Day-end balance") == 2
        assert "1,000.15" in txt and "955.05" in txt


def test_daily_close_long_ledger_no_truncation():
    from slice_ledger import Ledger
    from slice_notes import SPENDING
    from telegram_statement import Attachment, render
    import pypdfium2 as pdfium

    entries = [
        dict(
            occurred=f"2026-04-{day:02}",
            paise=-100,
            category=SPENDING,
            description="Travel " * 8,
        )
        for day in range(30, 0, -1)
    ]
    view = Ledger("Saved entries", entries, 10000)
    assert len(view.table()) < 3100
    assert view.table().count("2026-04-") == 30
    assert view.data()["rows"][0][-1] == "₹99.00"
    assert view.data()["rows"][-1][-1] == "₹70.00"
    with pdfium.PdfDocument(render(Attachment(view, "pdf"))) as report:
        assert len(report) == 3
        for i in range(len(report)):
            page = report[i]
            assert page.get_textpage().get_text_bounded().count("Day-end balance") == 10


def test_sheet_link_requested_after_saving(chat):
    app, mail, db, _ = chat
    send = app.chat
    unlock(send, mail)
    reply = send("2026-02-01\nOpening balance 50\n+100 salary\n2026-02-02\n-60 tea")
    saved = send(save_cmd(reply))
    assert "/sheet" in saved and "\n/ledger" in saved
    assert "Day close" in send("show me my day end balance")
    link = send("give me a temporary link to check my expenses")
    assert "Read-only" in link
    code = re.search(r"\b[0-9]{6,10}\b", mail[-1])[0]
    payload = json.loads(redeem(db, link.split("#")[-1], code)["body"])
    assert payload["source"] == "Saved entries" and payload["day_ends"] == [1, 2]
    assert [payload["rows"][i][-1] for i in payload["day_ends"]] == [
        "₹150.00",
        "₹90.00",
    ]
    assert len(mail) == 2


def test_expenses_unavailable_quota_does_not_increase_file_quota(chat, monkeypatch):
    app, mail, db, _ = chat
    send = app.chat
    # All document messages and ordinary replies to files stay on the 10 limit.
    profile_calls = []

    def profile(*_):
        profile_calls.append(1)
        return "profile"

    monkeypatch.setattr(telegram_private, "_answer", profile)
    previous = {"document": {"file_name": "example.csv"}}
    for i in range(10):
        assert send("Top 5 items", reply_to_message=previous) == "profile"
    assert "limit reached" in send("What about top 3?", reply_to_message=previous)
    unlock(send, mail)
    assert "No saved entries" in send("/balance")
    assert "No saved entries" in send("show my ledger")
    assert "Nothing saved yet" in send("-80 lunch")
    assert send("profile", document=previous["document"]) == ""
    assert len(mail) == 1 and len(profile_calls) == 10
    with db.begin() as conn:
        counts = dict(
            conn.exec_driver_sql(
                "SELECT bucket_key, request_count FROM api_rate_limit_buckets WHERE bucket_key LIKE 'tg:owner:%'"
            ).all()
        )
        assert counts == {"tg:owner:day": 12, "tg:owner:expenses:day": 5}


def test_expense_quota_duplicate_global_and_next_day(chat, monkeypatch):
    import os

    app, mail, db, _ = chat
    send = app.chat
    for _ in range(30):
        assert "locked" in send("/pdf")
    assert "limit reached" in send("/expenses")
    assert not mail
    assert send("/sheet") == ""
    assert "locked" in send("/lock")
    # The same update ID cannot be charged or executed on the other route.
    payload = update(
        {"TELEGRAM_WEBHOOK_SECRET": os.environ["TELEGRAM_WEBHOOK_SECRET"]},
        0,
        text="/start",
    )
    assert not telegram_private.handle(payload, db)["body"]
    assert "CSV" in send("/start")
    now = int(time.time())
    monkeypatch.setattr(time, "time", lambda: now + 86400)
    assert "email" in send("/expenses")
    assert len(mail) == 1


def test_named_ledgers_scope_chat_and_website(chat, monkeypatch):
    app, mail, db, owner = chat
    send = app.chat
    monkeypatch.setattr(telegram_private, "_answer", lambda *_: pytest.fail("planner"))
    for command in ("/use Picnic", "Bank statement", "/ledgers", "/ledger Bank"):
        assert "locked" in send(command)
    unlock(send, mail)
    for book, command, opening, note in [
        ("Slice", "/use Slice", 1000, "-20 snack"),
        ("Bank", "Bank statement", 2000, "+10 salary"),
        ("Picnic", "for picnic", 3000, "-50 taxi"),
        ("Weekend Trip", "/use weekend trip", 4000, "-40 food"),
    ]:
        assert book in send(command)
        preview = send(f"Opening balance {opening}\n{note}")
        assert book in preview
        assert book + " balance" in send(save_cmd(preview))
    summary = send("/ledgers")
    assert all(s in summary for s in ("Slice · ₹980.00", "Bank · ₹2,010.00",
                                        "Picnic · ₹2,950.00", "Weekend Trip · ₹3,960.00"))
    bank = send("show me my bank statement")
    assert "salary" in bank and "Bank  /" in bank and "Day close" in bank
    assert "taxi" not in bank and "snack" not in bank and "food" not in bank
    assert "snack" in send("/ledger Slice")
    assert "taxi" in send("Picnic ledger")
    assert "₹3,960.00" in send("/balance Weekend Trip")
    with db.begin() as conn:
        month = conn.scalar(text("SELECT substr(occurred,1,7) FROM personal_finance.entries LIMIT 1"))
        req = {"action": "list", "month": month}
        sheet = json.loads(personal_expenses._sheet(conn, owner, req).body)
        assert sheet["balances"] == {"Slice":98000,"Bank":201000,"Picnic":295000,"Weekend Trip":396000}
        assert {r["ledger"] for r in sheet["entries"]} == set(sheet["balances"])
        assert json.loads(personal_expenses._sheet(conn, str(uuid4()), req).body)["balances"] == {}


def test_preview_cannot_be_saved_to_a_different_ledger(chat):
    app, mail, db, owner = chat
    send = app.chat
    unlock(send, mail)
    note = send("Picnic: -80 lunch")
    assert "Picnic" in note
    assert "Pending Picnic" in send("/bank")
    assert "Pending Picnic" in send("/sheet Bank")
    assert "Picnic balance -₹80.00" in send(save_cmd(note))
    assert "No Bank" in send("Bank statement")
    assert "Bank" in send("/income 50 refund")
    assert "cleared" in send("/cancel")
    assert "No Bank" in send("/balance")
    assert "₹80.00" in send("/balance Picnic")
    assert "locked" in send("/lock")
    with db.begin() as conn:
        assert conn.scalar(text("SELECT active_ledger FROM personal_finance.telegram_access")) is None
        assert conn.scalar(text("SELECT ledger FROM personal_finance.entries")) == "Picnic"


def test_named_sheet_and_statement_copies(chat):
    import telegram_statement
    import pypdfium2 as pdfium

    app, mail, db, owner = chat
    send = app.chat
    unlock(send, mail)
    for note in ("Slice: -70 medicine", "Bank: -70 lunch"):
        assert "Saved 1" in send(save_cmd(send(note)))
    link = send("/sheet Bank")
    code = re.search(r"\b[0-9]{6,10}\b", mail[-1])[0]
    data = json.loads(redeem(db, link.split("#")[-1], code)["body"])
    assert data["ledger"] == "Bank" and data["rows"][0][1] == "lunch"
    with db.begin() as conn:
        view = bot.current_view(conn,bot._access(conn))
    assert view.book == "Bank" and len(view.entries) == 1
    with pdfium.PdfDocument(telegram_statement.render(telegram_statement.Attachment(view,"pdf"))) as pdf:
        page = pdf[0].get_textpage().get_text_bounded()
        assert "Bank ledger" in page and "medicine" not in page
    assert telegram_statement.render(telegram_statement.Attachment(view,"image")).startswith(b"\x89PNG")


def test_ledger_validation_and_website_category_isolation(chat):
    app, mail, db, owner = chat
    unlock(app.chat, mail)
    assert "Names start" in app.chat("/use bad/name")
    with db.begin() as conn:
        entry = dict(action="add", id=str(uuid4()), kind="expense", category="Travel",
                     description="Local bus", date="2026-04-21",month="2026-04",paise=5140)
        with pytest.raises(ValueError):
            personal_expenses._sheet(conn, owner, dict(entry,ledger="A"*25))
        result = json.loads(personal_expenses._sheet(conn,owner,dict(entry,ledger="bank")).body)
        assert result["balances"] == {"Bank":-5140}
        edited = dict(entry,action="edit",revision=1,ledger="Slice",category="Food")
        assert json.loads(personal_expenses._sheet(conn,owner,edited).body)["entries"][0]["ledger"] == "Bank"
    assert "Local bus" in app.chat("bank statement")
    assert "No Slice" in app.chat("/ledger Slice")


def enable_chat_test(monkeypatch, owner, start):
    import hashlib

    digest = hashlib.sha256(f"{owner}:test@example.invalid".encode()).hexdigest()
    for name in ("INSIGHTFLOW_EXPENSE_TEST", "INSIGHTFLOW_TELEGRAM_TEST"):
        monkeypatch.setenv(name, f"{start}:{digest}")


def test_chat_test_period_requires_code_and_cannot_extend_or_unlock_sheets(chat, monkeypatch):
    app, mail, db, owner = chat
    send = app.chat
    now = start = int(time.time())
    monkeypatch.setattr(time, "time", lambda: now)
    enable_chat_test(monkeypatch, owner, start)
    assert "locked" in send("/balance")
    unlock(send, mail)
    assert "Idle lock paused" in send("/expenses")
    now += 601
    assert "No saved entries" in send("check your entered balance")
    assert "Using Slice" in send("for my slice account")
    assert "Saved" in send(save_cmd(send("Picnic: -25 bus")))
    link = send("/sheet Picnic")
    code = re.search(r"\b[0-9]{6,10}\b", mail[-1])[0]
    now += 301
    assert redeem(db, link.split("#")[-1], code)["statusCode"] == 403
    now = start + 86399
    assert "Picnic" in send("/balance")
    assert not send.deadlines
    now += 1
    assert "locked" in send("/balance")
    unlock(send, mail)
    assert send.deadlines == [now + 300]


@pytest.mark.parametrize("mode", ["manual", "disabled", "wrong_user", "website_only"])
def test_test_grant_is_owner_only_revocable_and_manually_lockable(chat, monkeypatch, mode):
    app, mail, db, owner = chat
    now = int(time.time())
    monkeypatch.setattr(time, "time", lambda: now)
    enable_chat_test(monkeypatch, "other" if mode == "wrong_user" else owner, now)
    if mode == "website_only":
        monkeypatch.delenv("INSIGHTFLOW_TELEGRAM_TEST")
    send = app.chat
    unlock(send, mail)
    if mode in ("website_only", "wrong_user"):
        assert send.deadlines == [now + 300]
    elif mode == "manual":
        assert "locked" in send("/lock")
    else:
        monkeypatch.delenv("INSIGHTFLOW_TELEGRAM_TEST")
    now += 301
    assert "locked" in send("/balance")


def test_private_topic_shortcuts_saved_before_first_charge_and_restored_after_lock(chat, monkeypatch):
    app, mail, db, owner = chat
    send = app.chat
    monkeypatch.setattr(telegram_private, "_answer", lambda *_: pytest.fail("planner"))
    assert "locked" in send("Travel Expense")
    assert "locked" in send("/travel")
    unlock(send, mail)
    assert "/travel" not in send("/ledgers")
    assert "/travel" in send("Travel Expense")
    assert "/car_fuel" in send("Car Fuel Expense")
    assert "/music_lessons" in send("Create a topic called Music Lessons")
    assert "/music_lessons" in send("Create a Music Lessons ledger")
    assert "Car Fuel Expense" in send("/car_fuel")
    assert "Travel Expense" in send("/travel")
    with db.begin() as conn:
        sheet = json.loads(personal_expenses._sheet(conn, owner, {"action": "list", "month": "2026-12"}).body)
        assert sheet["topics"] == {"Travel Expense": "/travel", "Car Fuel Expense": "/car_fuel",
                                   "Music Lessons": "/music_lessons"}
        assert not sheet["entries"]
    assert "locked" in send("/lock")
    assert "locked" in send("/travel")
    now = int(time.time()) + 61
    monkeypatch.setattr(time, "time", lambda: now)
    unlock(send, mail)
    reply = send("/travel -55 bus")
    assert "Travel Expense" in reply and "Pending" in send("/car_fuel")
    assert "Saved" in send(save_cmd(reply))
    assert "Saved" in send(save_cmd(send("Car Fuel Expense: -125 diesel")))
    assert "bus" in send("travel statement")
    assert "diesel" not in send("/travel ledger")
    assert "diesel" in send("/car_fuel ledger")
    assert "/travel" in send("/topics")
    assert "No such shortcut" in send("/missing -10 taxi")
    assert "No such shortcut" in send("/missing")
    assert "Missing" not in send("/ledgers")


def test_private_shortcuts_resolve_only_the_paired_owners_topics(chat):
    from expense_ledgers import ensure_topic, topics

    app, mail, db, owner = chat
    other = str(uuid4())
    with db.begin() as conn:
        assert ensure_topic(conn, other, "Lessons Expense")[1] == "lessons"
        assert topics(conn, owner) == {}
    unlock(app.chat, mail)
    assert "No such shortcut" in app.chat("/lessons")
    assert "Lessons" not in app.chat("/ledgers")
    assert "/lessons" in app.chat("/use Lessons")
    assert "/lessons_2" in app.chat("/use Lessons Expense")
    assert "Using Lessons." in app.chat("/lessons")
    assert "Using Lessons Expense." in app.chat("/lessons_2")
    assert "/lock_ledger" in app.chat("/use Lock")
    assert "locked" in app.chat("/lock")
    with db.begin() as conn:
        assert topics(conn, other) == {"Lessons Expense": "lessons"}


def test_auto_purchase_privacy_preview_correction_and_reuse(chat, monkeypatch):
    from expense_ledgers import balances, topics
    app, mail, db, owner = chat
    send = app.chat
    other = str(uuid4())
    monkeypatch.setattr(telegram_private, "_answer", lambda *_: pytest.fail("file planner"))
    with db.begin() as conn:
        bot._save(conn, other, parse_note("-42 petrol", date.today())[0], "Other Garage")
    assert "locked" in send("I spent ₹500 on petrol today.")
    unlock(send, mail)
    first = send("I spent ₹500 on petrol today.")
    assert "Suggested topic · Car Fuel" in first and "₹500.00" in first
    assert "Car Fuel" in send("/ledger")
    corrected = send("/use Field Visits")
    assert "Updated topic · Field Visits" in corrected and "₹500.00" in corrected
    assert "latest preview" in send(save_cmd(first))
    with db.begin() as conn:
        assert topics(conn, owner) == {} and balances(conn, owner) == {}
    assert "/field_visits" in send(save_cmd(corrected))
    assert "Suggested topic · Field Visits" in send("petrol 35")
    assert "Nothing added" in send("/cancel")
    assert "Food" in send("Spent 75 on lunch")
    assert "locked" in send("/lock")
    with db.begin() as conn:
        assert topics(conn, owner) == {"Field Visits": "field_visits"}
        assert balances(conn, owner) == {"Field Visits": -50000}
        assert balances(conn, other) == {"Other Garage": -4200}


def test_auto_suggested_topics_save_and_manual_override(chat):
    from expense_ledgers import balances
    app, mail, db, owner = chat
    send = app.chat
    unlock(send, mail)
    assert "/car_fuel" in send("Car Fuel Expense")
    assert "/travel" in send("Travel Expense")
    assert "Suggested" not in send("-20 petrol")
    assert "Pending Travel Expense" in send("/use")
    send("/cancel")
    assert "Automatic topics" in send("/use")
    for note, name, slug in (
        ("I paid ₹14.50 for petorl", "Car Fuel Expense", "car_fuel"),
        ("Today I spent 55 on train ticket", "Travel Expense", "travel"),
        ("-100 pottery classes", "Pottery Classes", "pottery_classes"),
    ):
        draft = send(note)
        assert f"Suggested topic · {name}" in draft
        assert f"/{slug}" in send(save_cmd(draft))
        send("/ledger")
    with db.begin() as conn:
        assert balances(conn, owner) == {"Car Fuel Expense": -1450, "Travel Expense": -5500,
                                         "Pottery Classes": -10000}
    assert "Food" in send("-23 lunch")
    assert "Travel Expense" in send("/travel")
    assert "Saved" in send(save_cmd(send("/car_fuel")))


def test_auto_abstains_and_never_splits_statements(chat, monkeypatch):
    import expense_classifier as classifier
    app, mail, db, owner = chat
    send = app.chat
    unlock(send, mail)
    assert "Topic unclear" in send("-90 petrol and lunch")
    assert "Personal" in send("-50 something")
    send("/cancel")
    monkeypatch.setattr(classifier, "suggest", lambda *_: pytest.fail("not a single purchase"))
    for note in ("-80 lunch\n-25 bus", "+80 salary", "Transfer out 40", "Opening balance 90"):
        assert "Personal" in send(note)
        send("/cancel")
    send("/use Work")
    assert "Work" in send("I spent 60 on coffee")
    with db.begin() as conn:
        assert conn.scalar(text("SELECT count(*) FROM personal_finance.entries")) == 0


def test_auto_history_ties_abstain_and_correction_rechecks_balance(chat):
    from expense_ledgers import balances
    app, mail, db, owner = chat
    send = app.chat
    unlock(send, mail)
    with db.begin() as conn:
        for name in ("Work", "Trips"):
            bot._save(conn, owner, parse_note("-30 taxi", date.today())[0], name)
    assert "Topic unclear" in send("taxi 40")
    changed = send("/use Work")
    assert "₹70.00" in changed
    with db.begin() as conn:
        bot._save(conn, owner, parse_note("-10 tea", date.today())[0], "Work")
    assert "balance changed" in send(save_cmd(changed))
    with db.begin() as conn:
        assert balances(conn, owner)["Work"] == -4000


def test_menu_contains_expense_actions_and_preserves_private_shortcut(chat, monkeypatch):
    app, mail, db, owner = chat
    send = app.chat
    monkeypatch.setattr(telegram_private, "_answer", lambda *_: pytest.fail("planner"))
    guide = send("/help")
    for command in ("/start", "/expenses", "/verify", "/lock", "/use", "/new", "/topics",
                    "/ledgers", "/ledger", "/balance", "/expense", "/income", "/cancel",
                    "/save", "/sheet", "/pdf", "/image"):
        assert command in guide
    assert "locked" in send("/topics")
    unlock(send, mail)
    assert send("/triggers") == guide == send("show all triggers")
    assert "/menu" in send("/use Menu")
    assert "Using Menu." in send("/menu")
    assert send("/help") == guide


def test_class_topic_button_does_not_save_and_never_replays(chat):
    from expense_ledgers import topics, balances
    app, mail, db, owner = chat
    send = app.chat
    unlock(send, mail)
    first = send("I paid 800 for photography classes")
    assert "Photography Classes" in first and "Education" in first
    assert ["Choose Education"] in send.keyboard
    listed = send("/topics")
    assert "Unsaved preview · Photography Classes" in listed and "None yet" in listed
    assert "Choose Education" in send.keyboard[0]
    assert "unavailable" in send("Choose Other")
    changed = send("Choose Education")
    assert "Updated topic · Education" in changed and "₹800.00" in changed
    assert "latest preview" in send(save_cmd(first))
    assert "Nothing added" in send("/cancel")
    assert "unavailable" in send("Choose Education")
    with db.begin() as conn:
        assert topics(conn, owner) == balances(conn, owner) == {}


def test_mixed_purchase_offers_topics_without_fabricating_split(chat):
    from expense_ledgers import balances
    app, mail, db, owner = chat
    send = app.chat
    unlock(send, mail)
    pending = send("I paid ₹90 for petrol and lunch.")
    assert "Car Fuel or Food" in pending and "₹90.00" in pending
    assert "/save" not in pending and "Personal" not in pending
    assert ["Choose Car Fuel", "Choose Food"] in send.keyboard
    assert "Choose a topic" in send("/save ABCD1234")
    assert "Choose a topic" in send("/sheet")
    assert "Choose a topic" in send("/ledger")
    assert "Car Fuel or Food" in send("/topics")
    corrected = send("Choose Food")
    assert "Updated topic · Food" in corrected and "₹90.00" in corrected
    with db.begin() as conn:
        assert balances(conn, owner) == {}
    assert "Saved 1" in send(save_cmd(corrected))
    assert "unavailable" in send("Choose Car Fuel")
    with db.begin() as conn:
        assert balances(conn, owner) == {"Food": -9000}
    items, _ = parse_note("I paid 60 for petrol and 30 for lunch", date.today())
    assert [it["paise"] for it in items] == [-6000, -3000]


def test_topics_keyboard_private_paged_and_locked(chat):
    from expense_ledgers import ensure_topic
    app, mail, db, owner = chat
    with db.begin() as conn:
        ensure_topic(conn, str(uuid4()), "Another Owner")
        for i in range(10):
            ensure_topic(conn, owner, f"Topic {i}")
    send = app.chat
    unlock(send, mail)
    page = send("show my categories")
    assert "/topic_0" in page and "/topic_9" not in page and "1/2" in page
    assert ["/topics 2"] in send.keyboard
    page = send("/topics 2")
    assert "Another Owner" not in page and "/topic_9" in page and "2/2" in page
    assert ["/topics 1"] in send.keyboard
    assert "Using Topic 9" in send("/topic_9")
    assert "Selected · Topic 9" in send("/topics")
    assert "locked" in send("/lock")
    assert "locked" in send("/topics 2") and "topic_9" not in str(send.keyboard)
    assert "locked" in send("Choose Food")


@pytest.mark.parametrize("answer", ["60, 30", "lunch 30 petrol 60", "₹60 for petrol and ₹30 for lunch"])
def test_chat_split_review(chat, answer):
    from expense_ledgers import balances
    app, mail, db, owner = chat
    send = app.chat
    unlock(send, mail)
    assert "How much for petrol and how much for lunch" in send("I paid ₹90 for petrol and lunch.")
    assert "₹80.00" in send("50 and 30")
    assert "positive" in send("0, 90")
    assert "positive" in send("petrol 40 petrol 50")
    preview = send(answer)
    assert "petrol · Car Fuel · -₹60.00" in preview
    assert "lunch · Food · -₹30.00" in preview
    with db.begin() as conn:
        assert balances(conn, owner) == {}
    assert "Saved 2" in send(save_cmd(preview))
    assert "Nothing added" in send(save_cmd(preview))
    with db.begin() as conn:
        assert balances(conn, owner) == {"Car Fuel": -6000, "Food": -3000}


def test_split_cancel(chat):
    app, mail, db, owner = chat
    send = app.chat
    unlock(send, mail)
    send("-90 petrol and lunch")
    preview = send("60.25 and 29.75")
    assert "₹60.25" in preview
    send("/cancel")
    assert "Nothing added" in send(save_cmd(preview))


@pytest.mark.parametrize("mode", ["expenses", "all"])
def test_owner_test_mode_preserves_replay_and_lock(chat, monkeypatch, mode):
    app, mail, db, _ = chat
    send = app.chat
    monkeypatch.setenv("TELEGRAM_OWNER_TEST_MODE", mode)
    for _ in range(32):
        assert "locked" in send("/pdf")
    assert not mail
    for _ in range(10):
        assert "CSV" in send("/start")
    assert ("CSV" if mode == "all" else "limit reached") in send("/start")
    assert "locked" in send("/lock")


def test_import_slice_requires_unlock_and_empty_ledger(chat, monkeypatch):
    import telegram_slice_pdf as pdf
    from tests.test_telegram_slice_pdf import LINES
    app, mail, db, owner = chat
    send = app.chat
    monkeypatch.setenv("TELEGRAM_ALLOW_FILES", "1")
    monkeypatch.setattr(telegram_private, "_download", lambda doc: b"test")
    monkeypatch.setattr(pdf, "preview_pdf", lambda data, records: pdf._statement(LINES, records=records))
    def upload():
        return send("", caption="Import Slice", document=dict(file_name="test.pdf", file_id="abc", file_size=4))
    assert "Unlock" in upload()
    unlock(send, mail)
    send("-40 test")
    assert "pending" in upload()
    send("/cancel")
    assert "Imported 3" in upload()
    assert "already contains" in upload()
    with db.begin() as conn:
        assert bot.slice_state(conn, owner) == (11850, True)
        rows = conn.execute(text("SELECT description FROM personal_finance.entries ORDER BY entry_id")).scalars().all()
        assert rows == ["Opening balance", "Add money", "Interest", "Transfer to savings"]


def test_private_ledger_question(chat):
    app, mail, db, owner = chat
    send = app.chat
    prompt = "Show my Slice debits from 1-23 March 2025 up to Rs 400 not added back"
    assert "locked" in send(prompt)
    unlock(send, mail)
    with db.begin() as conn:

        def put(day, value, desc="Transfer to savings", who=owner):
            bot._save(
                conn,
                who,
                [
                    dict(
                        occurred=f"2025-03-{day:02}",
                        paise=value * 100,
                        description=desc,
                        category="Transfer",
                    )
                ],
            )

        put(1, -52)
        put(2, -52, who=str(uuid4()))
        put(3, -400)
        put(4, -75)
        put(6, -75)
        put(6, -900)
        put(7, 975, "Add money")
        put(24, -210)
    send("-35 coffee")
    result = send(prompt)
    assert "527.00" in result and "3 debits" in result, result
    assert "coffee" in send("/ledger")
    send("/cancel")
    assert "602.00" in send("List Slice debits between 0-400 for 1-23 March 2025")
    assert "975.00" in send("How much was credited in Slice for March 2025?")


def test_encrypted_chat_filters(chat, monkeypatch):
    import httpx
    from telegram_context import read
    from types import SimpleNamespace

    app, mail, db, owner = chat
    send = app.chat
    calls = []

    def nim(url, **opts):
        calls.append(opts["json"]["messages"][-1]["content"])
        return httpx.Response(
            200,
            request=httpx.Request("POST", url),
            json={
                "choices": [
                    {"message": {"content": "MAX" if "MAX" in calls[-1] else "LIST"}}
                ]
            },
        )

    monkeypatch.setattr(httpx, "post", nim)
    monkeypatch.setenv("NVIDIA_API_KEY", "test")
    unlock(send, mail)
    with db.begin() as conn:
        bot._save(
            conn, owner, parse_note("-73 coffee\n-112 ride\n-803 book", date.today())[0]
        )
    assert "185.00" in send("Show Slice debits under 250 for private-name")
    assert "112.00" in send("What if I exclude 73?")
    assert "Max " in send("Now show the highest of those")
    assert "112.00" in send("undo filter")
    assert "185.00" in send("undo filter")
    assert "112.00" in send("What if I exclude the coffee?")
    assert calls == [
        "OUTFLOW UPPER_BOUND LIST",
        "FOLLOW_UP REMOVE",
        "FOLLOW_UP MAX LIST",
        "FOLLOW_UP REMOVE",
    ]
    assert "cleared" in send("/forget")
    assert "first" in send("What if I exclude 73?")
    send("Show Slice debits under 250")
    with db.begin() as conn:
        row = bot._access(conn)
        assert row.query_context and "Slice" not in row.query_context
        assert not read(SimpleNamespace(**{**row._mapping, "owner_id": str(uuid4())}))
        assert not read(SimpleNamespace(**{**row._mapping, "grant_expires": 0}))
    send("/lock")
    with db.begin() as conn:
        assert bot._access(conn).query_context is None
