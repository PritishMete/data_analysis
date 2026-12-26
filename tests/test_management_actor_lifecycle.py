import pytest

from firebase_authz import management_domain


class _Result:
    def __init__(self, row):
        self.row = row

    def mappings(self):
        return self

    def first(self):
        return self.row


class _Db:
    def __init__(self, row):
        self.row = row
        self.sql = ""

    def execute(self, statement, params=None):
        self.sql = str(statement)
        return _Result(self.row)


@pytest.mark.parametrize(
    ("membership", "identity", "organization", "workspace"),
    [
        ("suspended", "active", "active", "active"),
        ("active", "revoked", "active", "active"),
        ("active", "active", "inactive", "active"),
        ("active", "active", "active", "inactive"),
    ],
)
def test_management_actor_rejects_every_inactive_authority_layer(
    membership, identity, organization, workspace
):
    db = _Db({
        "principal_id": "principal-1",
        "employee_id": "employee-1",
        "status": membership,
        "identity_status": identity,
        "organization_status": organization,
        "workspace_status": workspace,
        "organization_id": "org-1",
        "workspace_id": "workspace-1",
        "organization_name": "Example",
    })

    with pytest.raises(management_domain.AuthzError, match="Workspace authorization denied"):
        management_domain._actor(
            db,
            {"uid": "user-1", "sub": "user-1", "provider": "supabase"},
            "workspace-1",
        )

    assert "JOIN workspaces" in db.sql
    assert "o.status='active'" in db.sql
    assert "w.status='active'" in db.sql
    assert "m.status='active'" in db.sql
    assert "b.status='active'" in db.sql


def test_management_actor_accepts_only_active_organization_workspace_and_membership():
    db = _Db({
        "principal_id": "principal-1",
        "employee_id": "employee-1",
        "status": "active",
        "identity_status": "active",
        "organization_status": "active",
        "workspace_status": "active",
        "organization_id": "org-1",
        "workspace_id": "workspace-1",
        "organization_name": "Example",
    })

    result = management_domain._actor(
        db,
        {"uid": "user-1", "sub": "user-1", "provider": "supabase"},
        "workspace-1",
    )

    assert result["organization_id"] == "org-1"
    assert result["workspace_id"] == "workspace-1"
