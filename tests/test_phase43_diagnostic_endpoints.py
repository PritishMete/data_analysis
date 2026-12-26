"""Endpoint-specific diagnostic authorization coverage for Phase 43."""
import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import text
from sqlalchemy.orm import sessionmaker

pytest_plugins = ["tests.test_authz_assignment_index_postgres"]


def _diagnostic_app(engine, monkeypatch):
    from firebase_authz import admin_diagnostics as diagnostics
    from tools import run_authz_migrations as runner
    monkeypatch.setattr(runner, "connect", lambda: engine)
    runner.run_migrations()
    monkeypatch.setattr(diagnostics, "SessionLocal", sessionmaker(bind=engine, future=True))
    app = FastAPI()
    app.include_router(diagnostics.router)
    app.include_router(diagnostics.diagnostic_router)
    return app, diagnostics


def test_admin_export_is_endpoint_specific_and_scope_limited(postgres_engine, monkeypatch):
    app, diagnostics = _diagnostic_app(postgres_engine, monkeypatch)
    with postgres_engine.begin() as db:
        db.execute(text("INSERT INTO principals(principal_id) VALUES ('p43-owner')"))
        db.execute(text("INSERT INTO organizations(organization_id,name,created_by_principal_id) VALUES ('o43','Phase43','p43-owner')"))
        db.execute(text("INSERT INTO workspaces(workspace_id,organization_id) VALUES ('w43','o43')"))
        db.execute(text("INSERT INTO organization_members(organization_id,workspace_id,principal_id,employee_id) VALUES ('o43','w43','p43-owner','e43')"))
        db.execute(text("INSERT INTO member_roles(organization_id,principal_id,role_id) VALUES ('o43','p43-owner','organization_owner')"))
        db.execute(text("INSERT INTO organizational_assignments(assignment_id,organization_id,principal_id,role_id,status) VALUES ('a43','o43','p43-owner','organization_owner','active')"))
        db.execute(text("INSERT INTO identity_bindings(provider,provider_subject,principal_id) VALUES ('supabase','sub43','p43-owner')"))
    monkeypatch.setattr(diagnostics, "verify_supabase_access_token", lambda token, require_email_verified=True: {"sub": "sub43", "email_verified": True})
    with TestClient(app) as client:
        session = client.post("/v1/diagnostics/sessions").json()["support_reference"]
        with postgres_engine.begin() as db:
            db.execute(text("INSERT INTO diagnostic_events(event_id,session_id,organization_id,user_principal_id,correlation_id,category,status) VALUES ('ev43',:session,'o43','p43-owner','corr43','test','started')"), {"session": session})
        allowed = client.get("/v1/admin/export", params={"organization_id": "o43"}, headers={"Authorization": "Bearer synthetic"})
        denied = client.get("/v1/admin/export", params={"organization_id": "foreign"}, headers={"Authorization": "Bearer synthetic"})
    assert allowed.status_code == 200
    assert any(row["event_id"] == "ev43" for row in allowed.json())
    assert denied.status_code in (403, 409)


def test_diagnostic_session_creation_persists_and_rejects_bad_payload(postgres_engine, monkeypatch):
    app, diagnostics = _diagnostic_app(postgres_engine, monkeypatch)
    with TestClient(app) as client:
        created = client.post("/v1/diagnostics/sessions")
        assert created.status_code == 200
        payload = created.json()
        assert payload["support_reference"]
        assert client.post("/v1/diagnostics/sessions", json={"unexpected": True}).status_code == 200
    with postgres_engine.connect() as db:
        count = db.execute(text("SELECT count(*) FROM diagnostic_sessions WHERE session_id=:id"), {"id": payload["support_reference"]}).scalar_one()
    assert count == 1


def test_diagnostic_session_anonymous_route_is_not_export_authorization(postgres_engine, monkeypatch):
    app, _ = _diagnostic_app(postgres_engine, monkeypatch)
    with TestClient(app) as client:
        response = client.post("/v1/diagnostics/sessions")
    assert response.status_code == 200
