"""Offline webhook tests with synthetic identities and no provider calls."""
import asyncio
import json
import secrets
from unittest.mock import Mock

import httpx
import pytest

import telegram_nvidia as ai
import telegram_private as bot
from tests.test_telegram_private import OWNER, config, update  # noqa: F401


@pytest.fixture
def chat_api(config, monkeypatch):
    db, settings = config
    with db.begin() as conn:
        conn.exec_driver_sql("ATTACH DATABASE ':memory:' AS public")
        conn.exec_driver_sql("""CREATE TABLE public.conversation_memory (
            id INTEGER PRIMARY KEY, principal_id TEXT, workspace_id TEXT,
            intent_label TEXT, summary_ciphertext BLOB)""")
    monkeypatch.setenv("TELEGRAM_NVIDIA_CHAT", "1")
    monkeypatch.setenv("TELEGRAM_OWNER_TEST_MODE", "all")
    monkeypatch.setenv("TELEGRAM_CHAT_ALLOWLIST", str(OWNER + 1))
    key = secrets.token_hex(24)
    monkeypatch.setenv("NVIDIA_API_KEY", key)
    monkeypatch.setenv("NVIDIA_MODEL", "nvidia/synthetic")
    monkeypatch.setenv("NVIDIA_BASE_URL", "https://integrate.api.nvidia.com/v1/")
    calls = []
    typing = Mock()
    monkeypatch.setattr(ai, "telegram_post", typing)

    async def send(self, req, **kwargs):
        calls.append(req)
        return httpx.Response(200, request=req, json={"choices": [
            {"message": {"content": "Synthetic reply " + str(len(calls))}}
        ]})

    monkeypatch.setattr(httpx.AsyncClient, "send", send)

    def ask(i, message, sender=OWNER, bad=False):
        event = update(settings, i, text=message, chat={"id": sender, "type": "private"},
                       **{"from": {"id": sender, "is_bot": False}})
        if bad:
            event["headers"] = {}
        response = bot.handle(event, db)
        if not response["body"]:
            return response["statusCode"]
        reply = json.loads(response["body"])
        assert reply["chat_id"] == sender and reply["protect_content"]
        return reply["text"]

    return ask, calls, typing, db, key


def messages(req):
    return json.loads(req.content)["messages"]


def test_persistent_turns_across_connections_and_reset(chat_api, tmp_path):
    from sqlalchemy import create_engine, event

    _, calls, *_ = chat_api
    engine = create_engine("sqlite://")

    @event.listens_for(engine, "connect")
    def attach(conn, _):
        conn.execute("ATTACH DATABASE ? AS public", (str(tmp_path / "chat.db"),))

    with engine.begin() as db:
        db.exec_driver_sql("""CREATE TABLE public.conversation_memory (
            id INTEGER PRIMARY KEY, principal_id TEXT, workspace_id TEXT,
            intent_label TEXT, summary_ciphertext BLOB)""")
    try:
        assert ai.respond(engine, OWNER, "Choose a colour") == "Synthetic reply 1"
        engine.dispose()
        assert ai.respond(engine, OWNER, "Why that one?") == "Synthetic reply 2"
        assert messages(calls[-1])[1:] == [
            {"role": "user", "content": "Choose a colour"},
            {"role": "assistant", "content": "Synthetic reply 1"},
            {"role": "user", "content": "Why that one?"},
        ]
        assert "cleared" in ai.respond(engine, OWNER, "/reset")
        engine.dispose()
        with engine.begin() as db:
            assert db.exec_driver_sql("SELECT count(*) FROM public.conversation_memory").scalar_one() == 0
        ai.respond(engine, OWNER, "Fresh start")
        assert messages(calls[-1])[1:] == [{"role": "user", "content": "Fresh start"}]
    finally:
        engine.dispose()


def test_routing_and_auth(chat_api, caplog):
    ask, calls, typing, db, key = chat_api
    assert ask(1, "hello", bad=True) == 403
    assert ask(1, "hello", OWNER + 2) == 200
    assert not calls
    assert ask(1, "Explain rain") == "Synthetic reply 1"
    assert ask(1, "Replay") == 200
    assert len(calls) == 1
    typing.assert_called_once_with("sendChatAction", {"chat_id": OWNER, "action": "typing"}, 1)
    req = calls[0]
    assert str(req.url) == "https://integrate.api.nvidia.com/v1/chat/completions"
    assert req.headers["Authorization"] == "Bearer " + key
    assert json.loads(req.content)["model"] == "nvidia/synthetic"
    assert key not in caplog.text
    with db.begin() as c:
        blob = c.exec_driver_sql("SELECT summary_ciphertext FROM public.conversation_memory").scalar_one()
        assert b"Explain rain" not in blob
    for i, cmd in enumerate(("/start", "/help", "/status"), 2):
        assert "NVIDIA" in ask(i, cmd)
    assert len(calls) == 1


def test_isolation_reset(chat_api):
    ask, calls, *_ = chat_api
    guest = OWNER + 1
    ask(1, "Blue sky")
    ask(2, "Yellow sun", guest)
    ask(3, "Why?")
    assert [m["content"] for m in messages(calls[-1])[1:]] == [
        "Blue sky", "Synthetic reply 1", "Why?"
    ]
    assert "cleared" in ask(4, "/reset")
    ask(5, "Again?", guest)
    assert "Yellow sun" in str(messages(calls[-1]))
    assert "Blue sky" not in str(messages(calls[-1]))
    ask(6, "Again?")
    assert len(messages(calls[-1])) == 2
    assert "Send a general" in ask(7, "/expenses", guest)
    assert len(calls) == 5


def test_limits(chat_api):
    ask, calls, *_ = chat_api
    for i in range(6):
        ask(i, "word " * 360)
    assert "limit" in ask(7, "again")
    assert len(calls) == 6
    assert sum(len(m["content"]) for m in messages(calls[-1])) < 10500
    assert "Synthetic" in ask(8, "hello", OWNER + 1)


@pytest.mark.parametrize("code", [401, 429, 500, 200])
def test_provider_failure(chat_api, monkeypatch, caplog, code):
    ask, _, _, _, key = chat_api

    async def fail(self, req, **kwargs):
        return httpx.Response(code, request=req, json={"error": key})

    monkeypatch.setattr(httpx.AsyncClient, "send", fail)
    assert ask(1, "Explain rain") == ai.UNAVAILABLE
    assert key not in caplog.text


def test_deadline_and_length(chat_api, monkeypatch):
    ask, _, typing, *_ = chat_api
    typing.side_effect = OSError()
    async def timeout(messages):
        raise asyncio.TimeoutError()
    monkeypatch.setattr(ai, "generate", timeout)
    assert ask(1, "hello") == ai.TIMEOUT

    async def long(messages):
        return "🌊" * 5000, {}
    monkeypatch.setattr(ai, "generate", long)
    result = ask(2, "hello")
    assert len(result) < 3500 and "Shortened" in result


def test_fail_closed(chat_api, monkeypatch):
    ask, calls, *_ = chat_api
    assert "private" in ask(1, "/ask password not-real")
    assert "private" in ask(2, "/ask 123456")
    monkeypatch.setenv("NVIDIA_BASE_URL", "https://example.invalid")
    assert ask(3, "hello") == ai.UNAVAILABLE
    monkeypatch.delenv("NVIDIA_API_KEY")
    assert ask(4, "hello") == ai.UNAVAILABLE
    monkeypatch.delenv("TELEGRAM_NVIDIA_CHAT")
    assert ask(5, "hello", OWNER + 1) == 200
    assert "CSV" in ask(6, "hello")
    assert not calls

def test_webhook_operator_tool(monkeypatch, capsys):
    import sys
    from tools import telegram_webhook as tool

    post = Mock()
    secret = secrets.token_urlsafe(32)
    monkeypatch.setenv("TELEGRAM_WEBHOOK_SECRET", secret)
    monkeypatch.setenv("TELEGRAM_WEBHOOK_URL", "https://example.invalid/webhooks/telegram")
    monkeypatch.setattr(tool, "telegram_post", post)
    monkeypatch.setattr(sys, "argv", ["tool", "register"])
    with pytest.raises(SystemExit):
        tool.main()
    post.assert_not_called()
    monkeypatch.setattr(sys, "argv", ["tool", "register", "--confirm"])
    tool.main()
    assert post.call_args.args[0] == "setWebhook"
    assert post.call_args.args[1]["secret_token"] == secret
    monkeypatch.setattr(sys, "argv", ["tool", "remove", "--confirm"])
    tool.main()
    post.assert_called_with("deleteWebhook", {"drop_pending_updates": False}, timeout=10)
    assert secret not in capsys.readouterr().out


def test_never_echo_secrets(chat_api, monkeypatch, caplog):
    ask, calls, _, _, key = chat_api
    assert "credentials" in ask(1, key)
    assert not calls

    async def leaked(messages):
        return key, {}
    monkeypatch.setattr(ai, "generate", leaked)
    assert ask(2, "hello") == ai.UNAVAILABLE
    assert key not in caplog.text


def test_guest_restricted_to_chat(chat_api, monkeypatch):
    ask, calls, *_ = chat_api
    monkeypatch.setattr("telegram_expenses.expense_command", lambda *a: pytest.fail("guest ledger"))
    monkeypatch.setattr(bot, "_answer", lambda *a: pytest.fail("guest file"))
    for i, command in enumerate(("/ledger", "/memory", "/unlock", "/balance")):
        assert "general question" in ask(i, command, OWNER + 1)
    assert not calls

def test_full_window_and_combined_recall(chat_api):
    _, calls, _, engine, _ = chat_api
    for i in range(50):
        prompt = {0: "My kite is called Teal Fern", 49: "My canoe is called Lilac Sky"}.get(i, f"Round {i}")
        assert ai.respond(engine, OWNER, prompt).startswith("Synthetic")
    assert ai.respond(engine, OWNER+1, "Unrelated visitor").startswith("Synthetic")
    assert len(messages(calls[-1])) == 2
    ai.respond(engine, OWNER, "What were the kite and canoe called?")
    sent = messages(calls[-1])
    assert len(sent) == 102
    assert "independently" in sent[0]["content"]
    assert "Teal Fern" in sent[1]["content"] and "Lilac Sky" in sent[-3]["content"]
    user, cipher = ai.identity(OWNER)
    with engine.begin() as db:
        blob = db.scalar(ai.text("SELECT summary_ciphertext FROM public.conversation_memory WHERE " + ai.SCOPE),
                         {"user": user})
    assert b"Lilac Sky" not in blob
    history = json.loads(cipher.decrypt(blob))
    assert len(history) == 100 and history[0]["content"] == "Round 1"
    assert "Unrelated visitor" not in str(history)
    assert "cleared" in ai.respond(engine, OWNER, "/reset")
    ai.respond(engine, OWNER, "Recall?")
    assert len(messages(calls[-1])) == 2


def test_large_history_retrieves_multiple_subjects():
    history = []
    for i in range(50):
        subject = {0: "kite", 25: "canoe"}.get(i, "filler")
        history.extend([{"role": "user", "content": subject + " " + str(i)},
                        {"role": "assistant", "content": "x"*1500}])
    prior = ai.context(history, "What were the kite and canoe called?")
    assert sum(len(m["content"]) for m in prior) <= ai.PROMPT_HISTORY_CHARS
    assert prior[0] == history[0] and history[50] in prior
    assert prior[-4:] == history[-4:]
    assert prior[::2] == [m for m in prior if m["role"] == "user"]
