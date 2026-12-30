"""Opt-in NVIDIA chat. No access to finance, files, tools or website memory."""
import asyncio
import base64
import hashlib
import hmac
import http.client
import json
import os
import re
import time

from cryptography.fernet import Fernet
from sqlalchemy import text

from common import nvidia_nim

HELP = (
    "General chat goes to NVIDIA with up to 100 prior chat messages. Keep private information out. "
    "Use /ask for questions with numbers, /reset to clear AI context, "
    "and /status to check configuration. When linked, /history reads shared chat, "
    "/new starts fresh, /switch lists chats and /unlink disconnects."
)
UNAVAILABLE = "AI chat is temporarily unavailable. Please try again later."
TIMEOUT = "NVIDIA took too long. Please try a shorter question."
SCOPE = "principal_id=:user AND workspace_id='telegram:nim:v1' AND intent_label='tg-nim-v1'"
PRIVATE = re.compile(
    r"(?i)\b(?:otp|password|passcode|token|secret|verify|verification code|api key|"
    r"expenses?|debits?|credits?|balance|ledger|payment|spent|salary|income|bank|"
    r"account|upi|pin|cvv|inr|rupees?|paid)\b|[₹$€£]|https?://|(?:\d[ -]?){6,}|"
    r"[\w.+-]+@[\w.-]+|nvapi-|sk-[\w-]{12,}"
)


def enabled():
    return os.getenv("TELEGRAM_NVIDIA_CHAT") == "1"


def guest_allowed(sender):
    ids = os.getenv("TELEGRAM_CHAT_ALLOWLIST", "").split(",")
    return enabled() and str(sender) in {i.strip() for i in ids if i.strip().isdigit()}


def contains_credential(value):
    return any(os.getenv(k) and os.environ[k] in value for k in (
        "NVIDIA_API_KEY", "TELEGRAM_BOT_TOKEN", "TELEGRAM_WEBHOOK_SECRET",
        "INSIGHTFLOW_CHAT_DATABASE_URL", "INSIGHTFLOW_CHAT_SIGNING_KEY"
    ))


def telegram_post(method, payload, timeout=4):
    # Bot API paths contain a secret. Avoid HTTP client request logging and redirects.
    token = os.environ["TELEGRAM_BOT_TOKEN"]
    if not re.fullmatch(r"[0-9]+:[\w-]{20,}", token, re.ASCII):
        raise ValueError("Invalid bot configuration")
    conn = http.client.HTTPSConnection("api.telegram.org", timeout=timeout)
    try:
        conn.request("POST", f"/bot{token}/{method}", json.dumps(payload).encode(),
                     {"Content-Type": "application/json"})
        response = conn.getresponse()
        if response.status != 200 or not json.loads(response.read(8192)).get("ok"):
            raise RuntimeError("Bot request failed")
    finally:
        conn.close()


def identity(sender):
    secret = os.environ["TELEGRAM_WEBHOOK_SECRET"].encode()
    def derive(purpose):
        return hmac.digest(secret, f"tg-nim-v1:{purpose}:{sender}".encode(), hashlib.sha256)
    return "tg:" + derive("id").hex(), Fernet(base64.urlsafe_b64encode(derive("key")))


def claim_chat(db, sender):
    user, _ = identity(sender)
    count = db.scalar(text("""
        INSERT INTO api_rate_limit_buckets(bucket_key,window_start,request_count)
        VALUES (:key,:minute,1) ON CONFLICT (bucket_key) DO UPDATE SET
        request_count=CASE WHEN api_rate_limit_buckets.window_start=EXCLUDED.window_start
            THEN api_rate_limit_buckets.request_count+1 ELSE 1 END,
        window_start=EXCLUDED.window_start RETURNING request_count
    """), {"key": "tg:nim:" + user[3:35], "minute": int(time.time()) // 60 * 60})
    return count


HISTORY_MESSAGES = 100
PROMPT_HISTORY_CHARS = 8000
STOP = frozenset("the and for was were what which how did this that with first last called "
                 "name names give only unknown both reply from earlier please".split())


def terms(value):
    return set(re.findall(r"\w{3,}", value.casefold())) - STOP


def context(history, prompt):
    """Keep complete pairs in time order. Budget inference separately from storage."""
    pairs = [history[i:i+2] for i in range(0, len(history), 2)]
    candidates = set(range(len(pairs)))
    selected = []
    remaining = PROMPT_HISTORY_CHARS
    if sum(len(m["content"]) for m in history) <= remaining:
        return history
    wanted = terms(prompt)
    matches = [terms(" ".join(m["content"] for m in pair)) & wanted for pair in pairs]
    # Reserve recent context for follow-ups, then cover distinct requested subjects.
    while candidates:
        i = max(candidates, key=lambda j: (
            j == len(pairs) - 1, len(matches[j] & wanted), len(matches[j]), j))
        candidates.remove(i)
        size = sum(len(m["content"]) for m in pairs[i])
        if size <= remaining:
            selected.append(i)
            remaining -= size
            wanted -= matches[i]
    return [m for i in sorted(selected) for m in pairs[i]]


async def generate(messages):
    return await asyncio.wait_for(
        nvidia_nim.chat_completion(messages, max_tokens=700), timeout=15
    )


def complete(history, prompt):
    prior = context(history, prompt)
    messages = [{"role": "system", "content": (
        "You are InsightFlow's chat assistant. Answer concisely in plain text. "
        "For multiple questions, answer each part independently in the requested order. "
        "Check earlier user statements as well as your replies, including statements "
        "you acknowledged only with OK. Use the latest correction for each subject. "
        "Label each answer. If one detail is missing, report unknown only for that part. "
        "Earlier formatting instructions apply only to their original turn. "
        "You cannot read files, financial records or run actions. Never request secrets."
    )}, *prior, {"role": "user", "content": prompt}]
    # Do not replace Mangum's event loop in a warm Lambda.
    with asyncio.Runner(loop_factory=asyncio.new_event_loop) as runner:
        answer, _ = runner.run(generate(messages))
    if contains_credential(answer):
        raise ValueError("Unsafe reply")
    if len(answer) > 3400:
        answer = answer[:3340] + "\n[Shortened for Telegram. Ask for details.]"
    return answer


def respond(engine, sender, raw):
    command = raw.casefold()
    if command in {"/help", "/start"}:
        return HELP
    try:
        if command == "/status":
            nvidia_nim.configuration()
            return "NVIDIA chat configured. This is a configuration check only."
        user, cipher = identity(sender)
        scope = {"user": user}
        prompt = re.sub(r"^/ask(?:\s+|$)", "", raw, flags=re.I).strip()
        if command != "/reset":
            if not prompt or prompt.startswith("/") or len(prompt) > 2000:
                return "Send a general question of up to 2,000 characters. See /help."
            if PRIVATE.search(prompt) or prompt.isdigit() or contains_credential(prompt):
                return "I kept this message out of AI chat. Leave out private details."
        with engine.begin() as db:
            # Transaction-scoped, nonblocking, works across independent Lambda instances.
            if db.dialect.name == "postgresql" and not db.scalar(
                text("SELECT pg_try_advisory_xact_lock(hashtextextended(:user, 0))"), scope
            ):
                return "Your previous message is still processing. Please retry shortly."
            delete = text("DELETE FROM public.conversation_memory WHERE " + SCOPE)
            if command == "/reset":
                db.execute(delete, scope)
                return "AI chat context cleared. Saved notes and expenses are unchanged."
            blob = db.scalar(text("SELECT summary_ciphertext FROM public.conversation_memory "
                                  "WHERE " + SCOPE + " ORDER BY id DESC LIMIT 1"), scope)
            history = json.loads(cipher.decrypt(bytes(blob))) if blob else []
            try:
                telegram_post("sendChatAction", {"chat_id": sender, "action": "typing"}, 1)
            except Exception:
                pass  # A failed typing indicator must never retry inference.
            answer = complete(history, prompt)
            history.extend([{"role": "user", "content": prompt}, {"role": "assistant", "content": answer}])
            history = history[-HISTORY_MESSAGES:]
            db.execute(delete, scope)
            db.execute(text("""
                INSERT INTO public.conversation_memory
                  (principal_id, workspace_id, intent_label, summary_ciphertext)
                VALUES (:user,'telegram:nim:v1','tg-nim-v1',:blob)
            """), {**scope, "blob": cipher.encrypt(json.dumps(history).encode())})
            return answer
    except TimeoutError:
        return TIMEOUT
    except Exception:
        return UNAVAILABLE
