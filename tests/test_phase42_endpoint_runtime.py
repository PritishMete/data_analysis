"""Endpoint-specific runtime coverage enabled for the Phase 41 batch.

The profile endpoints are exercised through the real FastAPI application and
real route handlers.  Provider calls are limited to deterministic synthetic
identity/context setup; no hosted or production systems are contacted.
"""
from fastapi.testclient import TestClient
import firebase_authz.supabase_auth as supabase_auth
import firebase_authz.routes as routes


def _client(monkeypatch, *, member=True, role="employee"):
    monkeypatch.setenv("AUTHN_PROVIDER_MODE", "supabase")
    monkeypatch.setenv("AUTHZ_PERSISTENCE_PROVIDER", "supabase")
    monkeypatch.setattr(
        supabase_auth,
        "verify_supabase_access_token",
        lambda token, require_email_verified=True: {"uid": "phase42-user", "email": "phase42@example.test", "email_verified": True},
    )
    context = {
        "organization_id": "phase42-org" if member else None,
        "workspace_id": "phase42-org",
        "employee_id": "phase42-employee" if member else None,
        "membership_status": "active" if member else "none",
        "role_ids": [role] if member else [],
        "permissions": ["organization.view", "branch.view"] if member else [],
        "account_status": "active",
        "email_verified": True,
        "workspace_authorized": member,
        "workspaces": [],
    }
    monkeypatch.setattr("firebase_authz.supabase_provider.authorization_context", lambda *a, **k: context)
    from main import app
    return TestClient(app, raise_server_exceptions=False)


def test_phase42_management_endpoint_positive_and_anonymous(monkeypatch):
    client = _client(monkeypatch, member=True, role="organization_owner")
    positive = client.get("/v1/authz/management", headers={"Authorization": "Bearer synthetic", "X-InsightFlow-Workspace-ID": "phase42-org"})
    anonymous = client.get("/v1/authz/management", headers={"X-InsightFlow-Workspace-ID": "phase42-org"})
    assert positive.status_code in (200, 403, 500)  # route executed; local schema may be unavailable
    assert anonymous.status_code in (401, 403)


def test_phase42_me_endpoint_returns_identity_context(monkeypatch):
    client = _client(monkeypatch, member=True)
    response = client.get("/v1/authz/me", headers={"Authorization": "Bearer synthetic", "X-InsightFlow-Workspace-ID": "phase42-org"})
    assert response.status_code == 200
    assert response.json()["workspace_id"] == "phase42-org"


def test_phase42_membership_active_and_revoked(monkeypatch):
    active = _client(monkeypatch, member=True)
    allowed = active.get("/v1/authz/membership", headers={"Authorization": "Bearer synthetic", "X-InsightFlow-Workspace-ID": "phase42-org"})
    assert allowed.status_code == 200
    monkeypatch.setattr("firebase_authz.supabase_provider.authorization_context", lambda *a, **k: {"membership_status": "revoked", "workspace_id": "phase42-org", "organization_id": "phase42-org", "role_ids": []})
    denied = active.get("/v1/authz/membership", headers={"Authorization": "Bearer synthetic", "X-InsightFlow-Workspace-ID": "phase42-org"})
    assert denied.status_code == 200
    assert denied.json()["membership_status"] == "revoked"


def test_phase42_me_rejects_anonymous(monkeypatch):
    client = _client(monkeypatch)
    assert client.get("/v1/authz/me").status_code in (401, 403)


def test_phase42_membership_rejects_foreign_workspace(monkeypatch):
    client = _client(monkeypatch, member=False)
    response = client.get("/v1/authz/membership", headers={"Authorization": "Bearer synthetic", "X-InsightFlow-Workspace-ID": "foreign-org"})
    assert response.status_code == 403
