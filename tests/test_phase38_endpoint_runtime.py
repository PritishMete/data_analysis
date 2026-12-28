"""Endpoint-specific Phase 38 tests for five management routes."""
pytest_plugins = ["tests.test_authz_assignment_index_postgres"]

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import text
from sqlalchemy.orm import sessionmaker

from firebase_authz import management_domain, management_routes
from tests.test_authz_assignment_index_postgres import _seed_manager_assignments
from tools import run_authz_migrations as runner


@pytest.fixture()
def management_client(postgres_engine, monkeypatch):
    runner.apply_pending(postgres_engine)
    _seed_manager_assignments(postgres_engine)
    monkeypatch.setattr(management_domain, "SessionLocal", sessionmaker(bind=postgres_engine))
    monkeypatch.setenv("AUTHN_PROVIDER_MODE", "supabase")
    monkeypatch.setenv("AUTHZ_PERSISTENCE_PROVIDER", "supabase")

    def verified_subject(token, require_email_verified):
        if token != "phase38-token" or not require_email_verified:
            raise AssertionError("unexpected fixture token")
        return {"sub": "phase38-actor", "uid": "phase38-actor", "email_verified": True, "provider": "supabase"}

    monkeypatch.setattr(management_routes, "verify_supabase_access_token", verified_subject)
    app = FastAPI()
    app.include_router(management_routes.router)
    client = TestClient(app)
    headers = {"Authorization": "Bearer phase38-token", "X-InsightFlow-Workspace-ID": "workspace-a"}
    with postgres_engine.begin() as db:
        db.execute(text("INSERT INTO identity_bindings(provider, provider_subject, principal_id) VALUES ('supabase','phase38-actor','person-a')"))
        db.execute(text("INSERT INTO member_roles(organization_id, principal_id, role_id) VALUES ('org-a','person-a','manager')"))
    return client, headers, postgres_engine


@pytest.mark.parametrize(
    ("route", "key"),
    [
        ("locations", "locations"),
        ("sections", "sections"),
        ("people", "people"),
        ("assignments", "assignments"),
        ("overview", None),
    ],
)
def test_phase38_each_route_enforces_auth_scope_and_suspension(management_client, route, key):
    client, headers, engine = management_client
    path = f"/v1/authz/management/{route}"
    assert client.get(path).status_code == 401

    with engine.connect() as db:
        before = db.execute(text("SELECT count(*) FROM audit_events")).scalar_one()
    allowed = client.get(path, headers=headers)
    assert allowed.status_code == 200
    if key:
        assert key in allowed.json()

    foreign = {**headers, "X-InsightFlow-Workspace-ID": "workspace-foreign"}
    assert client.get(path, headers=foreign).status_code == 403

    with engine.begin() as db:
        db.execute(text("UPDATE organization_members SET status='suspended' WHERE principal_id='person-a'"))
    assert client.get(path, headers=headers).status_code == 403
    with engine.connect() as db:
        after = db.execute(text("SELECT count(*) FROM audit_events")).scalar_one()
    assert after == before
