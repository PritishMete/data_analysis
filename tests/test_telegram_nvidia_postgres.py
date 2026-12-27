"""Optional isolated PostgreSQL test. No project tables or real service calls."""
import os
import secrets
from concurrent.futures import ThreadPoolExecutor
from threading import Event

import pytest
from sqlalchemy import create_engine

import telegram_nvidia as ai


def test_concurrent_chats(monkeypatch):
    url = os.getenv("TELEGRAM_TEST_POSTGRES_URL", "")
    if not url.startswith("postgresql+psycopg://localhost:"):
        pytest.skip("Requires disposable local PostgreSQL")
    engine = create_engine(url)
    with engine.begin() as db:
        db.exec_driver_sql("""CREATE TABLE public.conversation_memory (
            id bigserial primary key, principal_id varchar(128), workspace_id varchar(128),
            intent_label varchar(64), summary_ciphertext bytea not null)""")
    entered, release = Event(), Event()

    async def generate(messages):
        if messages[-1]["content"] == "first":
            entered.set()
            assert release.wait(8)
        return "ok", {}

    monkeypatch.setattr(ai, "generate", generate)
    monkeypatch.setattr(ai, "telegram_post", lambda *args: None)
    monkeypatch.setenv("TELEGRAM_WEBHOOK_SECRET", secrets.token_urlsafe(32))
    with ThreadPoolExecutor(max_workers=2) as pool:
        first = pool.submit(ai.respond, engine, 111111, "first")
        try:
            assert entered.wait(4)
            assert "still processing" in ai.respond(engine, 111111, "/reset")
            assert ai.respond(engine, 222222, "second") == "ok"
        finally:
            release.set()
        assert first.result() == "ok"
    assert "cleared" in ai.respond(engine, 111111, "/reset")
    with engine.begin() as db:
        assert db.exec_driver_sql("SELECT count(*) FROM public.conversation_memory").scalar_one() == 1
    engine.dispose()
