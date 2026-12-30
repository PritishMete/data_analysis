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


def sqlite_links():
    ddl = Path("migrations/optional/shared_chat_v1.sql").read_text().split(";")[0]
    return ddl.replace("PRIMARY KEY (principal_id, workspace_id)",
                       "generation integer default 0, UNIQUE(principal_id,workspace_id,subject_id)")


@pytest.fixture()
def shared(chat_api, monkeypatch):
    ask, calls, _, db, _ = chat_api
    monkeypatch.setenv("INSIGHTFLOW_SHARED_CHAT", "1")
    monkeypatch.setenv("INSIGHTFLOW_MEMORY_KEY", base64.b64encode(os.urandom(32)).decode())
    monkeypatch.setattr(sc, "check_access", lambda db, scope, subject: None)
    with db.begin() as c:
        c.exec_driver_sql("ATTACH DATABASE ':memory:' AS private")
        c.exec_driver_sql(sqlite_links())
    return db, ask, calls


def visit(db, scope=A, op="open", cid=None, **kw):
    return sc.exchange(db, scope, sc.Action(action=op, conversation=cid, **kw), "web", subject=scope[0])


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
    original = sc.check_access
    monkeypatch.setattr(sc, "check_access", deny)
    assert "denied" in ask(4, "/history")
    monkeypatch.setattr(sc, "check_access", original)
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
        c.exec_driver_sql("CREATE SCHEMA private")
        for role in ("anon", "authenticated"):
            if not c.scalar(text("SELECT 1 FROM pg_roles WHERE rolname=:r"), {"r": role}):
                c.exec_driver_sql("CREATE ROLE " + role)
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
        c.exec_driver_sql(sqlite_links())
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
        c.exec_driver_sql("INSERT INTO identity_bindings VALUES ('second','supabase','alpha','active')")
    second = web("second", "open")
    assert not second["linked"] and not second["messages"] and second["conversation"] != cid
    for op, args in (("switch", {"target": cid}), ("reset", {}), ("unlink", {}),
                     ("send", {"message": "wrong", "request_id": uuid4()})):
        with pytest.raises(HTTPException):
            web("second", op, second["conversation"] if op == "switch" else cid, **args)
    with db.begin() as c:
        c.exec_driver_sql("UPDATE identity_bindings SET status='removed' WHERE provider_subject='first'")
    history = ask(3, "/history")
    reply = ask(4, "/ask Synthetic follow up")
    assert (history, reply) == ("Access denied.", "Access denied.")
    assert len(calls) == 1
    with pytest.raises(HTTPException):
        web("first", "open")
    assert "disconnected" in sc.telegram(db, OWNER, "/unlink", 50)
    assert "Connect" in ask(5, "/history")
    old_cid = cid
    cid = second["conversation"]
    code = web("second", "challenge", cid)["challenge"]
    proof = ask(6, "/link " + code).splitlines()[-1]
    with db.begin() as c:
        c.exec_driver_sql("UPDATE identity_bindings SET status='active'")
    with pytest.raises(HTTPException) as wrong:
        web("first", "confirm", old_cid, proof=proof)
    assert wrong.value.status_code == 403
    assert web("second", "confirm", cid, proof=proof)["linked"]
    assert "No messages" in sc.telegram(db, OWNER, "/history", 7)
    assert "Synthetic marker" in str(web("first", "open")["messages"])
    web("second", "send", cid, message="Second marker", request_id=uuid4())
    assert "Second marker" in sc.telegram(db, OWNER, "/history", 8)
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
            CREATE TABLE sections(organization_id text,section_id text,status text,location_id text);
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
                       "VALUES ('alpha','work',:tag,'first') ON CONFLICT(principal_id,workspace_id,subject_id) "
                       "DO UPDATE SET binding=:tag,subject_id='first'"), {"tag":tag})
    with db.begin() as c:
        sc.authorize(c, A, "first", tag, "open")
        # A writer waits only during the short private-row commit transaction.
        with pytest.raises(DBAPIError) as exc:
            with db.begin() as other:
                other.exec_driver_sql("SET LOCAL lock_timeout='200ms'")
                other.exec_driver_sql("UPDATE identity_bindings SET status='removed' WHERE provider_subject='first'")
        assert exc.value.orig.sqlstate == "55P03"
    assert "Shared chat" in sc.telegram(db, OWNER, "/history", 10)
    exercise_security_boundaries(db, monkeypatch, tag, legacy)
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
            assert c.scalar(text("SELECT revoked FROM private.chat_links WHERE subject_id='first'"))
            with pytest.raises(HTTPException):
                sc.check_access(c, A, "first")
            c.rollback()
    assert "disconnected" in sc.telegram(db, OWNER, "/unlink", 13)
    assert "Connect" in sc.telegram(db, OWNER, "/history", 14)
    exercise_chat_runtime(db, monkeypatch)
    db.dispose()


def exercise_security_boundaries(db, monkeypatch, tag, legacy):
    # Distinct databases share cluster roles in this disposable fixture.
    role = "chat_runtime_" + uuid4().hex
    with db.begin() as c:
        c.exec_driver_sql("CREATE ROLE " + role + " NOLOGIN")
        c.exec_driver_sql("GRANT USAGE ON SCHEMA private,auth TO " + role)
        c.exec_driver_sql("GRANT SELECT ON identity_bindings,principals,organizations,organization_members,"
                          "workspaces,member_roles,role_permissions,locations,sections,organizational_assignments,"
                          "organization_member_profiles,conversation_memory TO " + role)
        # Simulate a trusted backend with explicit private-table access, no BYPASSRLS
        # and no membership in any client role. This fixture policy is not a migration.
        c.exec_driver_sql("CREATE POLICY backend_fixture ON private.chat_links TO " + role +
                          " USING (subject_id='first') WITH CHECK (subject_id='first')")
        c.exec_driver_sql("GRANT SELECT (id,banned_until,deleted_at,email_confirmed_at) ON auth.users TO " + role)
        c.exec_driver_sql("GRANT SELECT,INSERT,UPDATE ON private.chat_links TO " + role)
        c.exec_driver_sql("GRANT INSERT,DELETE ON conversation_memory TO " + role)
        # PostgreSQL 16+ role creators need explicit SET membership without superuser.
        c.exec_driver_sql("GRANT " + role + " TO CURRENT_USER")
        c.exec_driver_sql("SET LOCAL ROLE " + role)
        assert not c.scalar(text("SELECT has_table_privilege(current_user,'auth.users','UPDATE')"))
        assert not c.scalar(text("SELECT has_table_privilege(current_user,'identity_bindings','UPDATE')"))
        sc.lock(c, tag)
        assert sc.thread(c, A, sc.Action(action="open"), "telegram", tag, subject="first")["linked"]

    def web(op="open", subject="first", cid=None, **kw):
        return sc.exchange(db, A, sc.Action(action=op, conversation=cid, **kw),
                           "web", subject=subject)

    def reconnect():
        current = web()
        assert not current["linked"] and current["relink_required"]
        cid = current["conversation"]
        code = web("challenge", cid=cid)["challenge"]
        proof = sc.telegram(db, OWNER, "/link " + code, 40).splitlines()[-1]
        assert web("confirm", cid=cid, proof=proof)["linked"]

    monkeypatch.setattr(sc.ai, "claim_chat", lambda *args: 1)
    monkeypatch.setattr(sc.ai, "complete", lambda *args: "preserved reply")
    assert sc.telegram(db, OWNER, "/ask Synthetic baseline", 20) == "preserved reply"
    first = web()
    second = web(subject="second")
    assert first["linked"] and not second["linked"] and not second["messages"]
    assert first["conversation"] != second["conversation"]
    with pytest.raises(HTTPException):
        web("switch", subject="second", cid=second["conversation"], target=first["conversation"])

    def change(sql):
        with db.begin() as writer:
            writer.exec_driver_sql("SET LOCAL lock_timeout='400ms'")
            writer.exec_driver_sql(sql)

    def revoke(*args):
        # The writer must actually commit during inference, not wait on the request.
        change("UPDATE organizational_assignments SET status='removed'")
        return "must never persist"

    monkeypatch.setattr(sc.ai, "complete", revoke)
    if legacy:
        with pytest.raises(HTTPException) as denied:
            web("send", cid=first["conversation"], message="Synthetic request", request_id=uuid4())
        assert denied.value.status_code == 403
    else:
        assert sc.telegram(db, OWNER, "/ask Synthetic request", 21) == "Access denied."
    with pytest.raises(HTTPException):
        web()
    assert sc.telegram(db, OWNER, "/history", 22) == "Access denied."
    change("UPDATE organizational_assignments SET status='active'")
    assert web()["messages"] == first["messages"]
    assert sc.telegram(db, OWNER, "/history", 23) == "Access denied."
    reconnect()
    change("UPDATE organizations SET status='inactive'")
    assert sc.telegram(db, OWNER, "/history", 24) == "Access denied."
    change("UPDATE organizations SET status='active'")
    assert sc.telegram(db, OWNER, "/history", 25) == "Access denied."
    reconnect()

    def restore_during_inference(*args):
        change("UPDATE organizational_assignments SET status='removed'")
        change("UPDATE organizational_assignments SET status='active'")
        return "discard after restoration"

    monkeypatch.setattr(sc.ai, "complete", restore_during_inference)
    with pytest.raises(HTTPException) as stale:
        web("send", cid=first["conversation"], message="Synthetic follow up", request_id=uuid4())
    assert stale.value.status_code == 409
    assert web()["messages"] == first["messages"]
    reconnect()

    # A grant that disappears during inference cannot authorize delivery
    # even if it is restored before the provider responds.
    assert sc.telegram(db, OWNER, "/ask Restore in flight", 29) == "Access denied."
    assert web()["messages"] == first["messages"]
    reconnect()
    change("UPDATE organizational_assignments SET location_id='sample',section_id='sample'")
    reconnect()
    for table in ("locations", "sections"):
        change("INSERT INTO " + table + " VALUES ('org','sample','active')")
        change("UPDATE " + table + " SET status='inactive'")
        assert sc.telegram(db, OWNER, "/history", 30) == "Access denied."
        change("UPDATE " + table + " SET status='active'")
        reconnect()

    def simultaneous(*args):
        assert web()["messages"] == first["messages"]
        with monkeypatch.context() as m:
            m.setattr(sc.ai, "complete", lambda *args: "winner")
            assert sc.telegram(db, OWNER, "/ask Concurrent question", 26) == "winner"
        return "obsolete"

    monkeypatch.setattr(sc.ai, "complete", simultaneous)
    request_id = uuid4()
    with pytest.raises(HTTPException) as stale:
        web("send", cid=first["conversation"], message="Concurrent web", request_id=request_id)
    assert stale.value.status_code == 409
    assert web()["messages"][-1]["content"] == "winner"

    def timeout(*args):
        raise TimeoutError()

    monkeypatch.setattr(sc.ai, "complete", timeout)
    assert sc.telegram(db, OWNER, "/ask Timeout", 27) == sc.ai.UNAVAILABLE
    monkeypatch.setattr(sc.ai, "complete", lambda *args: "retried")
    for _ in range(2):
        result = web("send", cid=first["conversation"], message="Concurrent web", request_id=request_id)
        assert len(result["messages"]) == len(first["messages"]) + 4
    assert "retried" in sc.telegram(db, OWNER, "/history", 28)


def exercise_chat_runtime(db, monkeypatch):
    """Run the real dispatcher with the restricted group, even on disposable PostgreSQL."""
    from sqlalchemy import event
    from security_hardening import DatabaseRateLimiter
    from tools import run_authz_migrations as runner

    with db.begin() as c:
        for role in ("service_role", "insightflow_chat_executor"):
            if not c.scalar(text("SELECT 1 FROM pg_roles WHERE rolname=:r"), {"r": role}):
                c.exec_driver_sql("CREATE ROLE " + role + " NOLOGIN")
        c.exec_driver_sql("GRANT insightflow_chat_executor TO CURRENT_USER")
        c.exec_driver_sql("CREATE SCHEMA extensions")
        c.exec_driver_sql("CREATE EXTENSION pgcrypto SCHEMA extensions")
    DatabaseRateLimiter(db).initialize()
    assert runner.apply_chat_runtime(db)
    assert not runner.apply_chat_runtime(db)
    secret = os.urandom(32)
    with db.begin() as c:
        c.execute(text("INSERT INTO private.chat_verifier VALUES(true,:key)"), {"key": secret})
    runtime = db.execution_options(chat_rpc=True)

    @event.listens_for(runtime, "begin")
    def restrict(c):
        c.exec_driver_sql("SET LOCAL ROLE insightflow_chat_executor")

    monkeypatch.setenv("INSIGHTFLOW_CHAT_SIGNING_KEY", secret.hex())
    monkeypatch.setattr(sc.rpc, "database", lambda _: runtime)
    with runtime.begin() as c:
        assert c.scalar(text("SELECT current_user")) == "insightflow_chat_executor"
        for table in ("private.chat_verifier", "private.chat_links", "public.conversation_memory"):
            assert not c.scalar(text("SELECT has_table_privilege(current_user,:t,'SELECT,INSERT,UPDATE,DELETE')"),
                                {"t": table})
        assert c.scalar(text("SELECT private.chat_request('{}',decode('00','hex'))")) is None

    def web(op="open", sub="first", **kw):
        return sc.exchange(runtime, A, sc.Action(action=op, **kw), "web", subject=sub)

    first = web()
    cid = first["conversation"]
    challenge = web("challenge", conversation=cid)["challenge"]
    proof = sc.telegram(runtime, OWNER, "/link " + challenge, 200).splitlines()[-1]
    assert web("confirm", conversation=cid, proof=proof)["linked"]
    assert not web(sub="second")["linked"]
    assert web(sub="second")["conversation"] != cid
    with pytest.raises(HTTPException):
        sc.exchange(runtime, ("alpha", "other"), sc.Action(action="open"), "web", subject="first")
    monkeypatch.setattr(sc.ai, "complete", lambda *args: "mock answer")
    web("send", conversation=cid, message="WEB TO TELEGRAM CHECK ALPHA", request_id=uuid4())
    assert "WEB TO TELEGRAM CHECK ALPHA" in sc.telegram(runtime, OWNER, "/history", 202)
    assert sc.telegram(runtime, OWNER, "/ask TELEGRAM TO WEB CHECK BRAVO", 203) == "mock answer"
    before = web()["messages"]
    assert before[-2]["content"] == "TELEGRAM TO WEB CHECK BRAVO"

    def revoke(*args):
        with db.begin() as c:
            c.exec_driver_sql("UPDATE organizational_assignments SET status='inactive'")
        return "discard"

    monkeypatch.setattr(sc.ai, "complete", revoke)
    assert sc.telegram(runtime, OWNER, "/ask In flight", 204) == "Access denied."
    with db.begin() as c:
        c.exec_driver_sql("UPDATE organizational_assignments SET status='active'")
    assert web()["messages"] == before
    assert sc.telegram(runtime, OWNER, "/history", 205) == "Access denied."
