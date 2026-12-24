import pytest

from firebase_authz import supabase_provider


class _Session:
    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False


def test_stale_owner_member_role_without_active_assignment_cannot_invite(monkeypatch):
    # The raw member_roles row is deliberately not consulted. The trusted
    # authorization context has no active management assignment.
    monkeypatch.setattr(supabase_provider, "SessionLocal", _Session)
    monkeypatch.setattr(
        supabase_provider,
        "_principal_for_claims",
        lambda *args: {
            "principal_id": "principal-1",
            "employee_id": "employee-1",
            "status": "active",
            "organization_id": "org-1",
            "workspace_id": "workspace-1",
            "role_ids": ["employee"],
            "permissions": ["data.view"],
        },
    )

    with pytest.raises(supabase_provider.AuthzError, match="Only an Organization Owner or Branch Head"):
        supabase_provider.create_invitation(
            {"uid": "user-1", "sub": "user-1", "provider": "supabase"},
            "workspace-1",
            "new-user@example.com",
            "data_analyst",
        )
