from fastapi.testclient import TestClient

from firebase_authz import routes


def test_delegation_revoke_route_uses_verified_supabase_actor(monkeypatch):
    monkeypatch.setenv("AUTHN_PROVIDER_MODE", "supabase")
    monkeypatch.setenv("AUTHZ_PERSISTENCE_PROVIDER", "supabase")
    monkeypatch.setattr(routes, "verify_id_token", lambda token: {"uid": "head", "sub": "head"})
    monkeypatch.setattr(routes, "require_email_verified", lambda claims: claims)
    called = {}
    monkeypatch.setattr(
        "firebase_authz.supabase_provider.revoke_delegation",
        lambda claims, workspace, delegation: called.update({
            "uid": claims["uid"], "workspace": workspace, "delegation": delegation,
        }) or True,
    )
    from main import app
    response = TestClient(app).post(
        "/v1/authz/delegations/dlg-1/revoke",
        json={"workspace_id": "workspace-1"},
        headers={"Authorization": "Bearer test-token"},
    )
    assert response.status_code == 200
    assert response.json() == {"success": True}
    assert called == {
        "uid": "head", "workspace": "workspace-1", "delegation": "dlg-1",
    }


def test_delegation_revoke_route_rejects_non_supabase_persistence(monkeypatch):
    monkeypatch.setenv("AUTHN_PROVIDER_MODE", "supabase")
    monkeypatch.setenv("AUTHZ_PERSISTENCE_PROVIDER", "firebase")
    from main import app
    response = TestClient(app).post(
        "/v1/authz/delegations/dlg-1/revoke",
        json={"workspace_id": "workspace-1"},
        headers={"Authorization": "Bearer test-token"},
    )
    assert response.status_code == 403
