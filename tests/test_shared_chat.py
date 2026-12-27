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
    monkeypatch.setattr(sc, "check_access", lambda db, scope, subject: None)
    with db.begin() as c:
        c.exec_driver_sql("ATTACH DATABASE ':memory:' AS private")
        c.exec_driver_sql(Path("migrations/optional/shared_chat_v1.sql").read_text().split(";")[0])
    return db, ask, calls


def visit(db, scope=A, op="open", cid=None, **kw):
    with db.begin() as c:
        return sc.thread(c, scope, sc.Action(action=op, conversation=cid, **kw), "web", subject=scope[0])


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
        for field in ("user_id", "principal_id", "workspace_id", "subject_id", "binding"):
            assert client.post("/v2/shared-chat", json={"action":"open", field:"beta"}).status_code == 422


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
            sc.check_access(c,A,"u")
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


def test_revoked_subject_cannot_use_replacement(chat_api, monkeypatch):
    from fastapi import Request, Response
    from firebase_authz import supabase_provider
    ask, calls, _, db, _ = chat_api
    monkeypatch.setenv("INSIGHTFLOW_SHARED_CHAT", "1")
    monkeypatch.setenv("INSIGHTFLOW_MEMORY_KEY", base64.b64encode(os.urandom(32)).decode())
    monkeypatch.setattr(sc, "engine", db)
    monkeypatch.setattr(supabase_provider, "authorization_context", lambda *a, **kw: dict(
        principal_id=A[0], workspace_id=A[1], workspace_authorized=True, permissions=["analysis.run"]))
    with db.begin() as c:
        c.connection.create_function("now", 0, lambda: 1)
        c.exec_driver_sql("ATTACH DATABASE ':memory:' AS private")
        c.exec_driver_sql(Path("migrations/optional/shared_chat_v1.sql").read_text().split(";")[0])
        c.exec_driver_sql("ATTACH DATABASE ':memory:' AS auth")
        c.exec_driver_sql("CREATE TABLE auth.users(id,email_confirmed_at,deleted_at,banned_until)")
        c.exec_driver_sql("CREATE TABLE identity_bindings(provider_subject, provider, principal_id, status)")
        c.exec_driver_sql("INSERT INTO auth.users VALUES ('first',1,NULL,NULL),('second',1,NULL,NULL)")
        c.exec_driver_sql("INSERT INTO identity_bindings VALUES ('first','supabase','alpha','active')")

    def web(sub, op, cid=None, **kwargs):
        req = Request({"type": "http"})
        req.state.verified_claims = {"provider": "supabase", "sub": sub}
        return sc.web(sc.Action(action=op, conversation=cid, **kwargs), Response(), req, A)

    cid = web("first", "open")["conversation"]
    code = web("first", "challenge", cid)["challenge"]
    proof = ask(1, "/link " + code).splitlines()[-1]
    assert web("first", "confirm", cid, proof=proof)["linked"]
    web("first", "send", cid, message="Synthetic marker", request_id=uuid4())
    assert "Synthetic marker" in ask(2, "/history")
    with db.begin() as c:
        c.exec_driver_sql("UPDATE identity_bindings SET status='removed'")
        c.exec_driver_sql("INSERT INTO identity_bindings VALUES ('second','supabase','alpha','active')")
    history = ask(3, "/history")
    reply = ask(4, "/ask Synthetic follow up")
    assert (history, reply) == ("Access denied.", "Access denied.")
    assert len(calls) == 1
    with pytest.raises(HTTPException):
        web("first", "open")
    assert not web("second", "unlink", cid)["linked"]
    assert "Connect" in ask(5, "/history")
    code = web("second", "challenge", cid)["challenge"]
    proof = ask(6, "/link " + code).splitlines()[-1]
    with db.begin() as c:
        c.exec_driver_sql("UPDATE identity_bindings SET status='active'")
    with pytest.raises(HTTPException) as wrong:
        web("first", "confirm", cid, proof=proof)
    assert wrong.value.status_code == 403
    assert web("second", "confirm", cid, proof=proof)["linked"]
    assert "Synthetic marker" in sc.telegram(db, OWNER, "/history", 7)
    assert web("second", "open")["conversation"] == cid


@pytest.mark.parametrize("legacy", [False, True])
def test_subject_migration_and_revocation_postgres(monkeypatch, legacy):
    """Uses only an explicitly disposable local PostgreSQL cluster."""
    from sqlalchemy.engine import make_url
    from sqlalchemy.exc import DBAPIError
    from tools import run_authz_migrations as runner

    url = os.getenv("SHARED_TEST_DB", "")
    if not url.startswith("postgresql+psycopg://localhost:"):
        pytest.skip("Only disposable localhost PostgreSQL")
    name = "test_" + uuid4().hex
    admin = create_engine(url, isolation_level="AUTOCOMMIT")
    with admin.connect() as c:
        c.exec_driver_sql("CREATE DATABASE " + name)
        for role in ("anon", "authenticated"):
            if not c.scalar(text("SELECT 1 FROM pg_roles WHERE rolname=:r"), {"r": role}):
                c.exec_driver_sql("CREATE ROLE " + role)
    admin.dispose()
    db = create_engine(make_url(url).set(database=name))
    runner.ensure_history(db)
    with db.begin() as c:
        c.exec_driver_sql(Path("migrations/0001_authz_supabase.sql").read_text())
        c.exec_driver_sql("""
            CREATE SCHEMA private;
            CREATE SCHEMA auth;
            CREATE TABLE auth.users(id text PRIMARY KEY, email_confirmed_at timestamptz,
                deleted_at timestamptz, banned_until timestamptz);
            CREATE TABLE organization_member_profiles(organization_id text,principal_id text,
                full_name text,email text,email_verified_at timestamp,phone_ciphertext bytea,
                phone_verified_at timestamp,address_line1 text,state text,country text,
                postal_code text,id_proof_type text,id_proof_ciphertext bytea);
            CREATE TABLE organizational_assignments(organization_id text,principal_id text,
                role_id text,status text,location_id text,section_id text);
            CREATE TABLE locations(organization_id text,location_id text,status text);
            CREATE TABLE sections(organization_id text,section_id text,status text);
            CREATE TABLE conversation_memory(principal_id text,workspace_id text,
                intent_label text,summary_ciphertext bytea);
            INSERT INTO conversation_memory VALUES ('existing','work','chat-v1','preserved');
            INSERT INTO principals(principal_id) VALUES ('alpha'),('beta');
            INSERT INTO organizations(organization_id,name,created_by_principal_id)
                VALUES ('org','Synthetic','alpha');
            INSERT INTO workspaces(workspace_id,organization_id) VALUES ('work','org');
            INSERT INTO organization_members(organization_id,workspace_id,principal_id,employee_id)
                VALUES ('org','work','alpha','e');
            INSERT INTO auth.users VALUES ('first',now(),NULL,NULL),('second',now(),NULL,NULL);
            INSERT INTO identity_bindings(provider,provider_subject,principal_id)
                VALUES ('supabase','first','alpha'),('supabase','second','alpha');
            INSERT INTO permissions VALUES ('analysis.run');
            INSERT INTO role_permissions VALUES ('organization_owner','analysis.run');
            INSERT INTO member_roles VALUES ('org','alpha','organization_owner');
            INSERT INTO organizational_assignments VALUES ('org','alpha','organization_owner','active',NULL,NULL);
        """)
        if legacy:
            c.exec_driver_sql("""
                CREATE TABLE private.chat_links(principal_id text,workspace_id text,binding text UNIQUE,
                    challenge text UNIQUE,candidate text,proof text,expires bigint,
                    PRIMARY KEY(principal_id,workspace_id));
                INSERT INTO private.chat_links VALUES ('alpha','work','obsolete');
                INSERT INTO insightflow_schema_migrations(version) VALUES ('shared_chat_v1');
            """)
        # Deliberately interrupt the upgrade before history can be committed.
        c.exec_driver_sql("ALTER TABLE auth.users RENAME TO users_offline")
    with pytest.raises(DBAPIError):
        runner.apply_shared_chat(db)
    with db.begin() as c:
        assert c.scalar(text("SELECT count(*) FROM insightflow_schema_migrations")) == int(legacy)
        assert not c.scalar(text("SELECT 1 FROM information_schema.columns WHERE table_schema='private' "
                                 "AND table_name='chat_links' AND column_name='subject_id'"))
        c.exec_driver_sql("ALTER TABLE auth.users_offline RENAME TO users")
    monkeypatch.setenv("INSIGHTFLOW_ENV", "test")
    monkeypatch.setattr(runner, "connect", lambda: db)
    monkeypatch.setattr(runner.sys, "argv", ["run_authz_migrations.py", "--shared-chat-only"])
    assert runner.main() == 0
    assert runner.main() == 0
    assert not runner.apply_shared_chat(db)
    monkeypatch.setenv("INSIGHTFLOW_MEMORY_KEY", base64.b64encode(os.urandom(32)).decode())
    monkeypatch.setenv("TELEGRAM_WEBHOOK_SECRET", os.urandom(32).hex())
    monkeypatch.setattr(sc.ai, "telegram_post", lambda *args: None)
    tag, _ = sc.ai.identity(OWNER)
    with db.begin() as c:
        assert not c.scalar(text("SELECT binding FROM private.chat_links"))
        assert bytes(c.scalar(text("SELECT summary_ciphertext FROM conversation_memory"))) == b"preserved"
        for role in ("anon", "authenticated"):
            assert not c.scalar(text("SELECT has_table_privilege(:r,'private.chat_links','SELECT,UPDATE,INSERT,DELETE')"), {"r":role})
        sc.check_access(c, A, "first")
        c.execute(text("INSERT INTO private.chat_links(principal_id,workspace_id,binding,subject_id) "
                       "VALUES ('alpha','work',:tag,'first') ON CONFLICT(principal_id,workspace_id) "
                       "DO UPDATE SET binding=:tag,subject_id='first'"), {"tag":tag})
        # A writer cannot revoke in the middle of the authenticated transaction.
        with pytest.raises(DBAPIError) as exc:
            with db.begin() as other:
                other.exec_driver_sql("SET LOCAL lock_timeout='200ms'")
                other.exec_driver_sql("UPDATE identity_bindings SET status='removed' WHERE provider_subject='first'")
        assert exc.value.orig.sqlstate == "55P03"
    assert "Shared chat" in sc.telegram(db, OWNER, "/history", 10)
    with db.connect() as c:
        c.exec_driver_sql("UPDATE organizational_assignments SET status='removed'")
        with pytest.raises(HTTPException):
            sc.check_access(c, A, "first")
        c.rollback()
    with db.begin() as c:
        c.exec_driver_sql("UPDATE identity_bindings SET status='removed' WHERE provider_subject='first'")
        sc.check_access(c, A, "second")
    for cmd in ("/history", "/ask hello", "/status", "/switch", "/new", "/reset"):
        assert sc.telegram(db, OWNER, cmd, 11) == "Access denied."
    with db.begin() as c:
        c.exec_driver_sql("UPDATE identity_bindings SET status='active'")
    assert sc.telegram(db, OWNER, "/history", 12) == "Access denied."
    for change in ("UPDATE organization_members SET status='suspended'",
                   "UPDATE auth.users SET banned_until=now()+interval '1 hour' WHERE id='first'",
                   "UPDATE identity_bindings SET principal_id='beta' WHERE provider_subject='first'",
                   "DELETE FROM auth.users WHERE id='first'"):
        with db.connect() as c:
            c.exec_driver_sql("UPDATE private.chat_links SET revoked=false")
            c.exec_driver_sql(change)
            assert c.scalar(text("SELECT revoked FROM private.chat_links"))
            with pytest.raises(HTTPException):
                sc.check_access(c, A, "first")
            c.rollback()
    assert "disconnected" in sc.telegram(db, OWNER, "/unlink", 13)
    assert "Connect" in sc.telegram(db, OWNER, "/history", 14)
    db.dispose()
