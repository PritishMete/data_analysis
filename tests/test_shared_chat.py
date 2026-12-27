import base64
import os
from pathlib import Path
from uuid import uuid4

import pytest
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, text


from memory_engine import shared_chat as sc
from tests.test_telegram_nvidia import chat_api, config, OWNER  # noqa: F401

A = ("alpha", "work")
B = ("beta", "work")


@pytest.fixture()
def shared(chat_api, monkeypatch):
    ask, calls, _, db, _ = chat_api
    monkeypatch.setenv("INSIGHTFLOW_SHARED_CHAT", "1")
    monkeypatch.setenv("INSIGHTFLOW_MEMORY_KEY", base64.b64encode(os.urandom(32)).decode())
    monkeypatch.setattr(sc, "check_access", lambda db, scope: None)
    with db.begin() as c:
        c.exec_driver_sql("ATTACH DATABASE ':memory:' AS private")
        c.exec_driver_sql(Path("migrations/optional/shared_chat_v1.sql").read_text().split(";")[0])
    return db, ask, calls


def visit(db, scope=A, op="open", cid=None, **kw):
    with db.begin() as c:
        return sc.thread(c, scope, sc.Action(action=op, conversation=cid, **kw), "web")


def pair(db, ask):
    cid = visit(db)["conversation"]
    code = visit(db, A, "challenge", cid)["challenge"]
    proof = ask(1, "/link " + code).splitlines()[-1]
    assert "expired" in ask(2, "/link " + code)
    with pytest.raises(HTTPException):
        visit(db, A, "confirm", cid, proof="bad")
    assert visit(db, A, "confirm", cid, proof=proof)["linked"]
    with pytest.raises(HTTPException):
        visit(db, A, "confirm", cid, proof=proof)
    return cid


def test_both_directions_and_retries(shared):
    db, ask, calls = shared
    cid = pair(db, ask)
    rid = uuid4()
    for _ in range(2):
        visit(db, A, "send", cid, message="Synthetic sunflower", request_id=rid)
    assert len(calls) == 1
    assert "Synthetic sunflower" in ask(3, "/history")
    assert "Synthetic reply" in ask(4, "/ask Which flower?")
    assert ask(4, "/ask Which flower?") == 200
    assert len(calls) == 2 and b"sunflower" in calls[-1].content
    rows = visit(db)["messages"]
    assert [m["source"] for m in rows] == ["web","web","telegram","telegram"]
    assert all(m["timestamp"] and m["conversation"] == cid for m in rows)
    assert visit(db, B)["messages"] == []
    assert visit(db, ("alpha","other"))["messages"] == []
    with pytest.raises(HTTPException):
        visit(db, B, "reset", cid)
    with db.begin() as c:
        assert all(b"sunflower" not in bytes(b) for b in c.scalars(text(
            "SELECT summary_ciphertext FROM public.conversation_memory")))
    assert "cleared" in ask(5, "/reset")
    assert not visit(db)["messages"]
    with pytest.raises(HTTPException):
        visit(db, A, "send", cid, message="Retry", request_id=rid)


def test_expiry_unlink_and_revocation(shared, monkeypatch):
    db, ask, _ = shared
    cid = pair(db, ask)
    b = visit(db, B)["conversation"]
    code = visit(db, B, "challenge", b)["challenge"]
    assert "Already linked" in ask(3, "/link " + code)
    def deny(*args):
        raise HTTPException(403)
    monkeypatch.setattr(sc, "check_access", deny)
    assert "denied" in ask(4, "/history")
    assert not visit(db, A, "unlink", cid)["linked"]
    with db.begin() as c:
        c.exec_driver_sql("UPDATE private.chat_links SET expires=0")
    assert "expired" in ask(5, "/link " + code)
    assert "Connect" in ask(6, "/history")


def test_web_unauthenticated_and_spoofing(shared):
    app = FastAPI()
    app.include_router(sc.router)
    with TestClient(app) as client:
        assert client.post("/v2/shared-chat", json={"action":"open"}).status_code == 401
        app.dependency_overrides[sc._verified_scope] = lambda: A
        assert client.post("/v2/shared-chat", json={"action":"open","user_id":"beta"}).status_code == 422


def test_shared_retention(shared, monkeypatch):
    db, _, _ = shared
    monkeypatch.setattr(sc.ai, "claim_chat", lambda *args: 1)
    monkeypatch.setattr(sc.ai, "complete", lambda h,p: "ok")
    cid = visit(db)["conversation"]
    for i in range(51):
        info = visit(db,A,"send",cid,message=f"Round {i}",request_id=uuid4())
    assert len(info["messages"]) == 100
    assert info["messages"][0]["content"] == "Round 1"
    assert visit(db,A,"new",cid)["conversation"] != cid


def test_postgres_lock_and_rls():
    url = os.getenv("SHARED_TEST_DB", "")
    if not url.startswith("postgresql+psycopg://localhost:"):
        pytest.skip("Only disposable localhost PostgreSQL")
    db = create_engine(url)
    with db.begin() as c:
        c.exec_driver_sql("CREATE SCHEMA private; CREATE ROLE anon; CREATE ROLE authenticated")
        c.exec_driver_sql(Path("migrations/optional/shared_chat_v1.sql").read_text())
        assert not c.scalar(text("SELECT has_table_privilege('authenticated','private.chat_links','SELECT')"))
        assert c.scalar(text("SELECT relrowsecurity FROM pg_class WHERE relname='chat_links'"))
        sc.lock(c,"one")
        with db.begin() as other:
            sc.lock(other,"two")
            with pytest.raises(HTTPException) as busy:
                sc.lock(other,"one")
            assert busy.value.status_code == 409
    db.dispose()

def test_switch_reset_only_active_and_no_foreign_threads(shared):
    db, ask, calls = shared
    cid = pair(db, ask)
    visit(db, A, "send", cid, message="old thread", request_id=uuid4())
    other = visit(db, B)["conversation"]
    fresh = visit(db,A,"new",cid)["conversation"]
    with pytest.raises(HTTPException):
        visit(db, A, "switch", fresh, target=other)
    assert "Synthetic reply" in ask(3, "/ask New question")
    assert b"old thread" not in calls[-1].content
    assert "cleared" in ask(4, "/reset")
    assert "selected" in ask(5, "/switch " + cid)
    assert visit(db)["messages"][0]["content"] == "old thread"
    assert "old thread" in ask(6, "/history")


def test_inactive_or_missing_identity_denied():
    db = create_engine("sqlite://")
    with db.begin() as c:
        c.exec_driver_sql("ATTACH DATABASE ':memory:' AS auth")
        c.exec_driver_sql("CREATE TABLE auth.users(id, email_confirmed_at, deleted_at, banned_until)")
        c.exec_driver_sql("CREATE TABLE identity_bindings(provider_subject, provider, principal_id, status)")
        c.connection.create_function("now",0,lambda: 1)
        c.exec_driver_sql("INSERT INTO identity_bindings VALUES ('u','supabase','alpha','active')")
        c.exec_driver_sql("INSERT INTO auth.users VALUES ('u',1,NULL,100)")
        with pytest.raises(HTTPException) as err:
            sc.check_access(c,A)
        assert err.value.status_code == 403
    db.dispose()


def test_no_sensitive_or_file_content(shared):
    db, _, calls = shared
    cid=visit(db)["conversation"]
    with pytest.raises(HTTPException):
        visit(db,A,"send",cid,message="Here is my password",request_id=uuid4())
    assert not calls
    assert not visit(db)["messages"]

def test_web_rechecks_current_access_before_read(shared, monkeypatch):
    db, _, _ = shared
    visit(db)
    def denied(*args):
        raise HTTPException(403)
    monkeypatch.setattr(sc, "check_access", denied)
    monkeypatch.setattr(sc, "engine", db)
    from fastapi import Request, Response
    request = Request({"type": "http"})
    request.state.verified_claims = {"provider": "supabase", "sub": "synthetic"}
    with pytest.raises(HTTPException) as error:
        sc.web(sc.Action(action="open"), Response(), request, A)
    assert error.value.status_code == 403


def test_same_principal_different_workspace(shared):
    db, _, _ = shared
    cid = visit(db)["conversation"]
    visit(db, A, "send", cid, message="synthetic marker", request_id=uuid4())
    other = ("alpha", "other")
    info = visit(db, other)
    assert not info["messages"]
    with pytest.raises(HTTPException):
        visit(db, other, "switch", info["conversation"], target=cid)
