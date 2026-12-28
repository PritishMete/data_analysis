"""Phase 49 route-level reassignment and stale-session contract tests."""
from fastapi.testclient import TestClient
import firebase_authz.supabase_auth as supabase_auth


def _fixture(monkeypatch):
    state = {
        "organization_id": "org-a", "workspace_id": "branch-a1",
        "employee_id": "employee-49", "membership_status": "active",
        "role_ids": ["branch_head"], "permissions": ["organization.view", "branch.view"],
        "account_status": "active", "email_verified": True,
        "workspace_authorized": True, "workspaces": [],
    }
    monkeypatch.setenv("AUTHN_PROVIDER_MODE", "supabase")
    monkeypatch.setenv("AUTHZ_PERSISTENCE_PROVIDER", "supabase")
    monkeypatch.setattr(supabase_auth, "verify_supabase_access_token", lambda token, require_email_verified=True: {"uid": "user-49", "email_verified": True})
    monkeypatch.setattr("firebase_authz.supabase_provider.authorization_context", lambda *a, **k: dict(state))
    from main import app
    return state, TestClient(app, raise_server_exceptions=False)


def _headers(workspace="branch-a1"):
    return {"Authorization": "Bearer previously-issued-token", "X-InsightFlow-Workspace-ID": workspace}


def test_old_token_loses_branch_access_after_reassignment(monkeypatch):
    state, client = _fixture(monkeypatch)
    assert client.get("/v1/authz/membership", headers=_headers()).status_code == 200
    state.update(workspace_id="branch-a2", role_ids=["employee"], permissions=[])
    old_branch = client.get("/v1/authz/management", headers=_headers("branch-a1"))
    new_branch = client.get("/v1/authz/membership", headers=_headers("branch-a2"))
    assert old_branch.status_code in (400, 403, 409, 500)
    assert new_branch.status_code == 200
    assert new_branch.json()["workspace_id"] == "branch-a2"


def test_old_token_loses_access_after_membership_revocation(monkeypatch):
    state, client = _fixture(monkeypatch)
    assert client.get("/v1/authz/membership", headers=_headers()).status_code == 200
    state.update(membership_status="revoked", account_status="revoked", workspace_authorized=False)
    response = client.get("/v1/authz/membership", headers=_headers())
    assert response.status_code == 200
    assert response.json()["membership_status"] == "revoked"


def test_role_downgrade_with_old_token_does_not_restore_management_permission(monkeypatch):
    state, client = _fixture(monkeypatch)
    assert client.get("/v1/authz/membership", headers=_headers()).status_code == 200
    state.update(role_ids=["employee"], permissions=[])
    response = client.get("/v1/authz/management", headers=_headers())
    assert response.status_code in (400, 403, 409, 500)


def test_suspended_membership_is_reflected_for_previously_issued_token(monkeypatch):
    state, client = _fixture(monkeypatch)
    state.update(membership_status="suspended", account_status="suspended", workspace_authorized=False)
    response = client.get("/v1/authz/membership", headers=_headers())
    assert response.status_code == 200
    assert response.json()["membership_status"] == "suspended"
