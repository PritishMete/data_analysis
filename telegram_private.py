"""Private owner webhook. No workspace privileges."""

import base64
import hashlib
import hmac
import http.client
import json
import logging
import os
import re
import ssl
import time

from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError

from slice_ledger import Table, export_command
from telegram_expense_menu import HOME, Menu, guide

PATH = "/webhooks/telegram"
MAX_BYTES = 5 * 1024 * 1024
_LOG = logging.getLogger(__name__)
_HELP = (
    "Send a CSV or XLSX file (up to 5 MB) with your question as its caption, "
    "or reply to your own file with a question. Send a file alone for a profile. "
    "Only send data you can share with Telegram. Questions and masked field names "
    "may go to the AI planner. Send a Slice PDF alone for a read-only statement. Caption Import Slice to add it to an unlocked empty Slice ledger."
)


def _reply(status=200, owner=None, message=None, *, expenses=False):
    body = ""
    if message:
        formatting = {}
        if isinstance(message, Table):
            table_text = message[:3500].split("\n\n/")[0]
            length = len(table_text.encode("utf-16-le")) // 2
            formatting = {"entities": [{"type": "pre", "offset": 0, "length": length}]}
        body = json.dumps(
            {
                "method": "sendMessage",
                "chat_id": owner,
                "text": message[:3500],
                **formatting,
                "protect_content": True,
                "link_preview_options": {"is_disabled": True},
                **(
                    {
                        "reply_markup": {
                            "keyboard": message.keys if isinstance(message, Menu) else HOME,
                            "resize_keyboard": True,
                            "is_persistent": True,
                        }
                    }
                    if expenses
                    else {}
                ),
            }
        )
    return {
        "statusCode": status,
        "headers": {"Content-Type": "application/json", "Cache-Control": "no-store"},
        "body": body,
    }


def _private(message, owner):
    if not isinstance(message, dict):
        return False
    sender, chat = message.get("from"), message.get("chat")
    return (
        isinstance(sender, dict)
        and isinstance(chat, dict)
        and sender.get("is_bot") is False
        and chat.get("type") == "private"
        and type(sender.get("id")) is int
        and type(chat.get("id")) is int
        and sender["id"] == chat["id"] == owner
        and not any(
            k in message
            for k in (
                "via_bot",
                "sender_chat",
                "business_connection_id",
                "forward_origin",
            )
        )
    )


def _claim(engine, update_id, secret, *, expense, lock, chat_sender=None):
    # PostgreSQL atomic claims also work across concurrent Lambda instances.
    # Existing buckets only. No document, filename, chat ID or text in the database.
    now = int(time.time())
    key = (
        "tg:event:" + hmac.new(secret.encode(), str(update_id).encode(), hashlib.sha256).hexdigest()
    )
    with engine.begin() as db:
        db.execute(
            text("""
            DELETE FROM api_rate_limit_buckets WHERE bucket_key LIKE 'tg:event:%'
            AND window_start < :cutoff
        """),
            {"cutoff": now - 1800},
        )
        claimed = db.execute(
            text("""
            INSERT INTO api_rate_limit_buckets(bucket_key,window_start,request_count)
            VALUES (:key,:now,1) ON CONFLICT (bucket_key) DO NOTHING RETURNING request_count
        """),
            {"key": key, "now": now},
        ).scalar_one_or_none()
        if claimed is None:
            return 0
        if chat_sender is not None:
            from telegram_nvidia import claim_chat
            return claim_chat(db, chat_sender)
        # Lock always works and still shares global update deduplication.
        if lock:
            return 1
        return count_action(db, now, expense=expense)


def count_action(db, now, *, expense=False):
    return db.execute(
        text("""
        INSERT INTO api_rate_limit_buckets(bucket_key,window_start,request_count)
        VALUES (:bucket,:day,1)
        ON CONFLICT (bucket_key) DO UPDATE SET
            window_start=EXCLUDED.window_start,
            request_count=CASE WHEN api_rate_limit_buckets.window_start=EXCLUDED.window_start
                THEN api_rate_limit_buckets.request_count+1 ELSE 1 END
        RETURNING request_count
    """),
        {
            "day": now - now % 86400,
            "bucket": "tg:owner:expenses:day" if expense else "tg:owner:day",
        },
    ).scalar_one()


def handle(event, engine, *, schedule=None):
    owner = os.environ.get("TELEGRAM_OWNER_ID", "")
    secret = os.environ.get("TELEGRAM_WEBHOOK_SECRET", "")
    if (
        event.get("rawPath") != PATH
        or not re.fullmatch("[1-9][0-9]{4,15}", owner)
        or not re.fullmatch("[A-Za-z0-9_-]{32,256}", secret)
    ):
        return _reply(404)
    if event.get("requestContext", {}).get("http", {}).get("method") != "POST":
        return _reply(405)
    tokens = [
        v
        for k, v in (event.get("headers") or {}).items()
        if k.lower() == "x-telegram-bot-api-secret-token"
    ]
    if (
        len(tokens) != 1
        or not isinstance(tokens[0], str)
        or not hmac.compare_digest(secret.encode(), tokens[0].encode())
    ):
        return _reply(403)
    body = event.get("body")
    if not isinstance(body, str) or len(body) > 128 * 1024:
        return _reply(413)
    try:
        raw = (
            base64.b64decode(body, validate=True).decode() if event.get("isBase64Encoded") else body
        )
        data = json.loads(raw)
    except (ValueError, RecursionError):
        return _reply(400)
    if not isinstance(data, dict):
        return _reply(400)
    msg, uid = data.get("message"), data.get("update_id")
    owner = int(owner)
    from telegram_nvidia import enabled, guest_allowed, respond, contains_credential, HELP
    if not isinstance(msg, dict) or not isinstance(msg.get("from"), dict):
        return _reply()
    sender = msg["from"].get("id")
    if not _private(msg, sender) or type(uid) is not int or not 0 <= uid < 2**63:
        return _reply()
    guest = sender != owner
    if guest and not guest_allowed(sender):
        return _reply()
    stamp = msg.get("date")
    if type(stamp) is not int or not -30 <= time.time() - stamp <= 600:
        return _reply()
    from telegram_expenses import expense_command, expense_intent
    from telegram_ledger_routes import route_ledger

    raw_text = msg.get("text") if isinstance(msg.get("text"), str) else ""
    raw_text = raw_text.strip()
    command = raw_text.casefold()
    original = msg.get("reply_to_message")
    plain = bool(raw_text) and not msg.get("document") and not (
        isinstance(original, dict) and original.get("document")
    )
    if guest and not plain:
        return _reply()
    shared = enabled() and os.getenv("INSIGHTFLOW_SHARED_CHAT") == "1"
    special = command.split(" ", 1)[0] in {"/link", "/unlink", "/history", "/new", "/switch"}
    direct = enabled() and plain and (
        (shared and special) or
        command in {"/reset", "/status", "/ask"} or command.startswith("/ask ")
    )
    intent = None if guest or direct else expense_intent(msg)
    expense = intent is not None
    chat = guest or direct or (
        enabled() and plain and not expense and not command.startswith("/")
        and command not in {"help", "menu", "commands", "triggers", "show commands", "show all triggers"}
    )
    lock = expense and intent[0].casefold() == "/lock"
    # Applies only after private sender verification. Retain replay protection
    # and usage counters, even when testing without the daily cutoffs.
    mode = os.environ.get("TELEGRAM_OWNER_TEST_MODE", "")
    unlimited = mode == "all" or (mode == "expenses" and expense)
    limit = 30 if expense else 10
    try:
        n = _claim(engine, uid, secret, expense=expense, lock=lock,
                   chat_sender=sender if chat else None)
    except SQLAlchemyError:
        return _reply(503)
    if chat and n > 6:
        return _reply(200, sender, "Chat limit reached. Retry next minute.") if n == 7 else _reply()
    if n == 0 or (not chat and not unlimited and n > limit + 1):
        return _reply()
    if not chat and not unlimited and n == limit + 1:
        scope = "expense chat" if expense else "file analysis and help"
        return _reply(200, owner, f"Daily {scope} limit reached. Try again after midnight UTC.")
    if enabled() and plain and contains_credential(raw_text):
        return _reply(200, sender, "Please don't send credentials.")
    if (guest or direct) and shared:
        from memory_engine.shared_chat import telegram
        result = telegram(engine, sender, raw_text, uid)
        if result is not None:
            return _reply(200, sender, result)
    if guest or direct:
        return _reply(200, sender, respond(engine, sender, raw_text))
    try:
        from telegram_conversation_memory import handle_memory

        memory_reply = handle_memory(engine, msg, expense)
        if memory_reply is not None:
            return _reply(200, owner, memory_reply)
        if chat and shared:
            from memory_engine.shared_chat import telegram
            result = telegram(engine, sender, raw_text, uid)
            if result is not None:
                return _reply(200, sender, result)
        if chat:
            return _reply(200, owner, respond(engine, owner, raw_text))
        if not msg.get("document") and command in {
            "/help", "help", "menu", "commands", "triggers", "show commands", "show all triggers"
        }:
            menu = guide()
            if enabled():
                menu = Menu(HELP + "\n\n" + menu, menu.keys)
            return _reply(200, owner, menu, expenses=True)
        if not msg.get("document") and command == "/start":
            return _reply(
                200,
                owner,
                "Hi, I'm InsightFlow, your private data analyst.\n\n"
                + (HELP + "\n\n" if enabled() else "")
                + _HELP
                + "\n\nSend /expenses to unlock expenses by email here in chat. "
                "See /help for all commands and /topics for your private shortcuts. "
                "Telegram keeps message history. Use /lock before switching chats "
                "or I normally lock after 5 minutes without an expense command.",
                expenses=True,
            )
        caption = str(msg.get("caption") or "").strip()
        if msg.get("document") and caption.casefold() == "import slice":
            from telegram_slice_pdf import import_statement

            return _reply(200, owner, import_statement(engine, msg, schedule), expenses=True)
        if msg.get("document") and (
            export_command(caption)
            or route_ledger(caption)
            or re.match(
                r"^(?:/(?:help|verify|unlock|ledgers|use|save|income|expenses?|balance|lock|cancel|sheet|pdf|image|ledger)\b|\d{6,10}$)",
                caption, re.I
            )
        ):
            return _reply(200, owner, "Send expense commands separately from files.")
        if expense:
            # Expense traffic must never fall through into the file planner.
            result = expense_command(engine, msg, schedule, intent)
            if not isinstance(result, str):
                from telegram_statement import deliver
                if deliver(owner, result):
                    return _reply()
                result = "Could not confirm attachment delivery. Check the chat before retrying."
            return _reply(200, owner, result, expenses=True)
        answer = _answer(msg, owner)
    except _FileUnavailable:
        answer = (
            "I couldn't retrieve the file from Telegram automatically. "
            "Please wait a moment, then reply to the file with your question."
        )
    except (ValueError, KeyError, TypeError, LookupError):
        answer = (
            "I couldn't read this file. Use a CSV or XLSX with a header row and consistent columns."
        )
    except (OSError, http.client.HTTPException, RuntimeError):
        _LOG.warning("telegram_analysis result=unavailable")
        answer = "I couldn't complete this request. Please try again later."
    return _reply(200, owner, answer)


class _FileUnavailable(RuntimeError):
    """Never attach a request path, response body or original exception."""


def _server_delay(response):
    header = response.getheader("Retry-After")
    if header is not None:
        # An unsupported date or excessive delay must never cause a fast retry.
        return int(header) if re.fullmatch(r"\d{1,6}", header) else None
    if response.status == 429:
        try:
            delay = json.loads(response.read(8192))["parameters"]["retry_after"]
        except (KeyError, TypeError, ValueError):
            return None
        return delay if type(delay) is int and delay >= 0 else None
    return 0


def _telegram_request(path, payload, limit, *, deadline):
    # Only getFile and document reads are replayable. Never retry a bot reply,
    # rate-limit claim or AI request. A fresh socket replaces any broken one.
    metadata = payload is not None
    stage = "metadata" if metadata else "content"
    for attempt in range(1, 4):
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            break
        conn = http.client.HTTPSConnection("api.telegram.org", timeout=min(6, remaining))
        wait = 0
        try:
            if metadata:
                conn.request(
                    "POST",
                    path,
                    body=json.dumps(payload).encode(),
                    headers={"Content-Type": "application/json"},
                )
            else:
                conn.request("GET", path)
            response = conn.getresponse()
            if response.status != 200:
                reason = f"http_{int(response.status)}"
                wait = (
                    _server_delay(response)
                    if response.status in (408, 429, 500, 502, 503, 504)
                    else None
                )
            else:
                data = response.read(limit + 1)
                if len(data) > limit:
                    raise ValueError("Invalid response size")
                if data and (metadata or len(data) == limit):
                    if attempt > 1:
                        _LOG.info(
                            "telegram_file stage=%s recovered_attempt=%d",
                            stage,
                            attempt,
                        )
                    return data
                reason = "short_read"
        except ssl.SSLCertVerificationError:
            reason, wait = "certificate", None
        except TimeoutError:
            reason = "timeout"
        except (OSError, http.client.IncompleteRead, http.client.RemoteDisconnected):
            reason = "connection"
        except http.client.HTTPException:
            reason, wait = "protocol", None
        finally:
            conn.close()
        delay = max(0.25 * 2 ** (attempt - 1), wait or 0)
        retry = (
            attempt < 3 and wait is not None and delay <= 3 and time.monotonic() + delay < deadline
        )
        _LOG.warning(
            "telegram_file stage=%s attempt=%d reason=%s retry=%s",
            stage,
            attempt,
            reason,
            retry,
        )
        if not retry:
            break
        time.sleep(delay)
    raise _FileUnavailable("Telegram file unavailable")


def _download(doc):
    token = os.getenv("TELEGRAM_BOT_TOKEN", "")
    if not re.fullmatch(r"[0-9]{5,16}:[A-Za-z0-9_-]{30,128}", token):
        raise RuntimeError("File access unavailable")
    deadline = time.monotonic() + 18
    info = json.loads(
        _telegram_request(
            f"/bot{token}/getFile", {"file_id": doc["file_id"]}, 8192, deadline=deadline
        )
    )
    result = info.get("result") if isinstance(info, dict) else None
    if not isinstance(result, dict) or info.get("ok") is not True:
        raise RuntimeError("File metadata unavailable")
    path = result.get("file_path", "")
    if not re.fullmatch(r"documents/[a-zA-Z0-9_-]+\.(csv|xlsx|pdf)", path, re.IGNORECASE):
        raise ValueError("Unsupported document path")
    if result.get("file_size") != doc["file_size"]:
        raise ValueError("Mismatched file metadata")
    content = _telegram_request(
        f"/file/bot{token}/{path}", None, doc["file_size"], deadline=deadline
    )
    if len(content) != doc["file_size"]:
        raise ValueError("Incomplete file")
    return content


def _answer(message, owner):
    question = message.get("caption") or message.get("text") or ""
    if not isinstance(question, str):
        return _HELP
    question = question.strip()
    if len(question) > 1000:
        return "Please shorten the question to 1,000 characters."
    doc = message.get("document")
    original = message.get("reply_to_message")
    if not doc and _private(original, owner):
        doc = original.get("document")
    if not isinstance(doc, dict):
        return _HELP
    if os.environ.get("TELEGRAM_ALLOW_FILES") != "1":
        return "File analysis is disabled."
    suffix = "." + str(doc.get("file_name", "")).rsplit(".", 1)[-1].lower()
    if (
        suffix not in (".csv", ".xlsx", ".pdf")
        or type(doc.get("file_size")) is not int
        or not 0 < doc["file_size"] <= MAX_BYTES
        or not re.fullmatch(r"[\w-]{1,512}", doc.get("file_id", ""), re.ASCII)
    ):
        return _HELP
    if suffix == ".pdf":
        from telegram_slice_pdf import preview_pdf
        if doc["file_size"] > 2_000_000:
            return "Send a Slice PDF up to 2 MB. Nothing saved."
        return preview_pdf(_download(doc))
    from telegram_analysis import analyze, read_file

    frame = read_file(_download(doc), suffix)
    if question.casefold().strip(" ?.") in (
        "",
        "profile",
        "/profile",
        "describe",
        "summarize",
        "how many rows",
        "describe this dataset",
    ):
        columns = ", ".join(str(c)[:60] for c in frame.columns[:20])
        if len(frame.columns) > 20:
            columns += " …"
        return (
            f"{len(frame):,} rows · {len(frame.columns)} columns · {int(frame.isna().sum().sum()):,} missing cells\n"
            + columns
            + "\nReply to the file with your question."
        )
    return analyze(question, frame)
