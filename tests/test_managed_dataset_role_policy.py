import pytest

from firebase_authz import supabase_provider


class _Result:
    def __init__(self, *, row=None, scalar=None, scalars=None):
        self._row = row
        self._scalar = scalar
        self._scalars = scalars or []

    def mappings(self):
        return self

    def __iter__(self):
        return iter(self._scalars)

    def first(self):
        return self._row

    def scalar_one_or_none(self):
        return self._scalar

    def scalars(self):
        return self

    def all(self):
        return self._scalars


class _Db:
    def __init__(
        self, roles, grant=None, manager_locations=None, branch_locations=None,
        protected=True, location_id="branch-1", owner_locations=None,
        manager_upload_grants=None,
    ):
        self.roles = roles
        self.grant = grant
        self.manager_locations = manager_locations or []
        self.manager_upload_grants = (
            self.manager_locations if manager_upload_grants is None else manager_upload_grants
        )
        self.branch_locations = branch_locations or []
        self.owner_locations = ["branch-1"] if owner_locations is None else owner_locations
        self.protected = protected
        self.location_id = location_id
        self.queries = []

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, statement, params=None):
        sql = str(statement)
        params = params or {}
        self.queries.append(sql)
        if "FROM manager_dataset_upload_grants g" in sql:
            return _Result(scalars=self.manager_upload_grants)
        if "FROM organizational_assignments oa" in sql and "oa.location_id=:location" in sql:
            return _Result(scalar=1 if params.get("location") == self.location_id else None)
        if "FROM delegations d" in sql:
            return _Result(scalar=None)
        if "FROM locations" in sql:
            return _Result(scalars=self.owner_locations)
        if "FROM authorization_resources" in sql:
            return _Result(row={"resource_type": "dataset", "owner_principal_id": "owner"})
        if "FROM dataset_authorization" in sql:
            return _Result(row={"protected_original": self.protected, "location_id": self.location_id})
        if "FROM resource_grants" in sql:
            return _Result(scalar=self.grant)
        if "FROM member_roles" in sql:
            return _Result(scalars=self.roles)
        if "role_id='branch_head'" in sql or (
            "FROM organizational_assignments oa" in sql
            and (params or {}).get("role") == "branch_head"
        ):
            return _Result(scalars=self.branch_locations)
        if "role_id='manager'" in sql or (
            "FROM organizational_assignments oa" in sql
            and (params or {}).get("role") == "manager"
        ):
            return _Result(scalars=self.manager_locations)
        raise AssertionError(f"Unexpected authorization query: {sql}")


class _SessionFactory:
    def __init__(self, db):
        self.db = db

    def __call__(self):
        return self.db

    def begin(self):
        return self.db


def _context(roles):
    return {
        "workspace_authorized": True,
        "workspace_id": "workspace-1",
        "organization_id": "org-1",
        "principal_id": "principal-1",
        "role_ids": roles,
        "permissions": ["dataset.upload"] if "branch_head" in roles or "organization_owner" in roles else [],
    }


@pytest.mark.parametrize(
    "resource_grant",
    [None, [], ["dataset.view_original"], ["dataset.upload"], ["dataset.upload_original"]],
)
def test_manager_cannot_write_original_without_explicit_branch_upload_grant(monkeypatch, resource_grant):
    # Per-dataset resource permissions never replace the branch-level grant.
    db = _Db(
        ["manager"], grant=resource_grant, manager_locations=["branch-1"],
        manager_upload_grants=[],
    )
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider, "authorization_context",
        lambda claims, workspace_id: _context(["manager"]),
    )
    with pytest.raises(supabase_provider.AuthzError, match="no active upload grant"):
        supabase_provider.authorize_dataset(
            {"uid": "manager-1", "sub": "manager-1", "provider": "supabase"},
            "workspace-1", "dataset-1", "dataset.upload",
        )


def test_manager_with_explicit_branch_upload_grant_can_publish_original(monkeypatch):
    db = _Db(
        ["manager"], manager_locations=["branch-1"],
        manager_upload_grants=["branch-1"],
    )
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider, "authorization_context",
        lambda claims, workspace_id: _context(["manager"]),
    )
    result = supabase_provider.authorize_dataset(
        {"uid": "manager-1", "sub": "manager-1", "provider": "supabase"},
        "workspace-1", "dataset-1", "dataset.upload",
    )
    assert result["authorized"] is True
    assert result["location_id"] == "branch-1"
    assert result["upload_role_id"] == "manager"


def test_manager_with_stale_upload_permission_cannot_bypass_missing_branch_grant(monkeypatch):
    context = _context(["manager"])
    context["permissions"] = ["dataset.upload"]
    db = _Db(
        ["manager"], manager_locations=["branch-1"],
        manager_upload_grants=[],
    )
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider, "authorization_context",
        lambda claims, workspace_id: context,
    )
    with pytest.raises(supabase_provider.AuthzError, match="no active upload grant"):
        supabase_provider.authorize(
            {"uid": "manager-1", "sub": "manager-1", "provider": "supabase"},
            "workspace-1", "dataset.upload", None,
        )


def test_manager_upload_grant_cannot_authorize_another_branch(monkeypatch):
    db = _Db(
        ["manager"], manager_locations=["branch-b"],
        location_id="branch-a", manager_upload_grants=["branch-b"],
    )
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider, "authorization_context",
        lambda claims, workspace_id: _context(["manager"]),
    )
    with pytest.raises(supabase_provider.AuthzError, match="no active upload grant"):
        supabase_provider.authorize_dataset(
            {"uid": "manager-1", "sub": "manager-1", "provider": "supabase"},
            "workspace-1", "dataset-1", "dataset.upload",
        )


def test_manager_cannot_upload_into_an_unprotected_dataset_record(monkeypatch):
    db = _Db(
        ["manager"], manager_locations=["branch-1"],
        manager_upload_grants=["branch-1"], protected=False,
    )
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(supabase_provider, "authorization_context", lambda claims, workspace_id: _context(["manager"]))
    with pytest.raises(supabase_provider.AuthzError, match="published, branch-scoped original"):
        supabase_provider.authorize_dataset(
            {"uid": "manager-1", "sub": "manager-1", "provider": "supabase"},
            "workspace-1", "dataset-ordinary", "dataset.upload",
        )


def test_organization_owner_cannot_write_original_dataset(monkeypatch):
    db = _Db(["organization_owner"], owner_locations=["branch-1"])
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider, "authorization_context",
        lambda claims, workspace_id: {
            **_context(["organization_owner"]),
            "permissions": ["dataset.upload", "dataset.manage_acl"],
        },
    )
    with pytest.raises(
        supabase_provider.AuthzError,
        match="Organization Owners are read-only",
    ):
        supabase_provider.authorize_dataset(
            {"uid": "owner-1", "sub": "owner-1", "provider": "supabase"},
            "workspace-1", "dataset-1", "dataset.upload",
        )

def test_organization_owner_cannot_delete_branch_original(monkeypatch):
    db = _Db(["organization_owner"], owner_locations=["branch-1"])
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider, "authorization_context",
        lambda claims, workspace_id: _context(["organization_owner"]),
    )

    with pytest.raises(supabase_provider.AuthzError, match="Only the active Branch Head"):
        supabase_provider.authorize_dataset(
            {"uid": "owner-1", "sub": "owner-1", "provider": "supabase"},
            "workspace-1", "dataset-1", "dataset.delete",
        )


def test_branch_head_cannot_delete_original_from_another_branch(monkeypatch):
    db = _Db(
        ["branch_head"], branch_locations=["branch-b"],
        location_id="branch-a",
    )
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider, "authorization_context",
        lambda claims, workspace_id: _context(["branch_head"]),
    )

    with pytest.raises(supabase_provider.AuthzError, match="outside your Branch Head scope"):
        supabase_provider.authorize_dataset(
            {"uid": "head-1", "sub": "head-1", "provider": "supabase"},
            "workspace-1", "dataset-from-branch-a", "dataset.delete",
        )


def test_branch_head_can_delete_original_within_its_assigned_branch(monkeypatch):
    db = _Db(
        ["branch_head"], branch_locations=["branch-a"],
        location_id="branch-a",
    )
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider, "authorization_context",
        lambda claims, workspace_id: _context(["branch_head"]),
    )

    result = supabase_provider.authorize_dataset(
        {"uid": "head-1", "sub": "head-1", "provider": "supabase"},
        "workspace-1", "dataset-from-branch-a", "dataset.delete",
    )

    assert result["authorized"] is True
    assert result["location_id"] == "branch-a"


def test_organization_owner_cannot_manage_branch_original_acl(monkeypatch):
    db = _Db(["organization_owner"], owner_locations=["branch-1"])
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider, "authorization_context",
        lambda claims, workspace_id: {
            **_context(["organization_owner"]),
            "permissions": ["dataset.manage_acl"],
        },
    )

    with pytest.raises(
        supabase_provider.AuthzError,
        match="Only the active Branch Head",
    ):
        supabase_provider.authorize_dataset(
            {"uid": "owner-1", "sub": "owner-1", "provider": "supabase"},
            "workspace-1", "dataset-1", "dataset.manage_acl",
        )


def test_branch_head_cannot_upload_original_into_another_branch(monkeypatch):
    db = _Db(
        ["branch_head"], branch_locations=["branch-b"],
        location_id="branch-a",
    )
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider, "authorization_context",
        lambda claims, workspace_id: _context(["branch_head"]),
    )

    with pytest.raises(supabase_provider.AuthzError, match="selected branch"):
        supabase_provider.authorize_dataset_upload_scope(
            {"uid": "head-1", "sub": "head-1", "provider": "supabase"},
            "workspace-1",
            location_id="branch-a",
        )


def test_branch_head_can_upload_original_within_assigned_branch_without_manager_grant(monkeypatch):
    db = _Db(["branch_head"], branch_locations=["branch-1"])
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider,
        "authorization_context",
        lambda claims, workspace_id: {
            **_context(["branch_head"]),
            "permissions": ["dataset.upload"],
        },
    )

    result = supabase_provider.authorize_dataset(
        {"uid": "head-1", "sub": "head-1", "provider": "supabase"},
        "workspace-1",
        "dataset-1",
        "dataset.upload",
    )

    assert result["authorized"] is True
    assert result["location_id"] == "branch-1"


@pytest.mark.parametrize("role", ["employee", "team_lead", "data_analyst", "data_scientist", "data_quality_analyst"])
def test_non_manager_roles_cannot_upload(monkeypatch, role):
    db = _Db([role])
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider,
        "authorization_context",
        lambda claims, workspace_id: _context([role]),
    )

    with pytest.raises(supabase_provider.AuthzError, match="Only the assigned Branch Head"):
        supabase_provider.authorize_dataset(
            {"uid": "member-1", "sub": "member-1", "provider": "supabase"},
            "workspace-1",
            "dataset-1",
            "dataset.upload",
        )


def test_member_can_create_copy_only_when_explicitly_granted(monkeypatch):
    db = _Db(["team_lead"], grant=["dataset.create_working_copy"])
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider,
        "authorization_context",
        lambda claims, workspace_id: _context(["team_lead"]),
    )

    result = supabase_provider.authorize_dataset(
        {"uid": "lead-1", "sub": "lead-1", "provider": "supabase"},
        "workspace-1",
        "dataset-1",
        "dataset.create_working_copy",
    )

    assert result["authorized"] is True


def test_member_without_copy_grant_cannot_create_copy(monkeypatch):
    db = _Db(["team_lead"], grant=[])
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider,
        "authorization_context",
        lambda claims, workspace_id: _context(["team_lead"]),
    )

    with pytest.raises(supabase_provider.AuthzError, match="has not been authorized for copying"):
        supabase_provider.authorize_dataset(
            {"uid": "lead-1", "sub": "lead-1", "provider": "supabase"},
            "workspace-1",
            "dataset-1",
            "dataset.create_working_copy",
        )


def test_organization_owner_cannot_create_working_copy_even_with_resource_grant(monkeypatch):
    db = _Db(["organization_owner"], grant=["dataset.create_working_copy"])
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider,
        "authorization_context",
        lambda claims, workspace_id: _context(["organization_owner"]),
    )

    with pytest.raises(
        supabase_provider.AuthzError,
        match="Organization Owners have read-only oversight",
    ):
        supabase_provider.authorize_dataset(
            {"uid": "owner-1", "sub": "owner-1", "provider": "supabase"},
            "workspace-1",
            "dataset-1",
            "dataset.create_working_copy",
        )


class _GrantDb:
    def __init__(self, *, actor_location="branch-1", target_principal="manager-principal",
                 target_manager_active=True):
        self.actor_location = actor_location
        self.target_principal = target_principal
        self.target_manager_active = target_manager_active
        self.calls = []

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def begin(self):
        return self

    def execute(self, statement, params=None):
        sql = str(statement)
        params = params or {}
        self.calls.append((sql, params))
        if "FROM dataset_authorization" in sql:
            return _Result(row={
                "location_id": "branch-1",
                "protected_original": True,
                "status": "active",
            })
        if "FROM identity_bindings b" in sql and "JOIN organization_members m" in sql:
            return _Result(scalar=self.target_principal)
        if "SELECT resource_type FROM authorization_resources" in sql:
            return _Result(row={"resource_type": "dataset"})
        if "FROM organizational_assignments oa" in sql and "oa.role_id='manager'" in sql:
            return _Result(scalar=1 if self.target_manager_active else None)
        if "FROM organizational_assignments oa" in sql and (
            "role_id='branch_head'" in sql or params.get("role") == "branch_head"
        ):
            return _Result(scalars=[self.actor_location] if self.actor_location else [])
        if "FROM organizational_assignments oa" in sql and "mr.role_id=oa.role_id" in sql:
            principal = str(params.get("principal") or "")
            if principal == "head-principal":
                return _Result(scalars=[{
                    "assignment_id": "assignment-head",
                    "location_id": self.actor_location,
                    "section_id": None,
                    "role_id": "branch_head",
                }] if self.actor_location else [])
            if principal == self.target_principal and self.target_manager_active:
                return _Result(scalars=[{
                    "assignment_id": "assignment-manager",
                    "location_id": "branch-1",
                    "section_id": None,
                    "role_id": "manager",
                }])
            return _Result(scalars=[])
        if "UPDATE working_copy_assignments" in sql:
            assert "a.principal_id=:target" in sql and "wc.source_dataset_id=:dataset" in sql
            assert "'wc_dg_'" in sql and "status='revoked'" in sql
            return _Result()
        if "INSERT INTO resource_grants" in sql or "DELETE FROM resource_grants" in sql or "INSERT INTO audit_events" in sql:
            return _Result()
        raise AssertionError(f"Unexpected grant query: {sql}")


class _ResourceGrantDb:
    def __init__(self, resource_type):
        self.resource_type = resource_type
        self.calls = []

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def begin(self):
        return self

    def execute(self, statement, params=None):
        sql = str(statement)
        self.calls.append((sql, params or {}))
        if "FROM identity_bindings b" in sql and "JOIN organization_members m" in sql:
            return _Result(row={"principal_id": "target-principal", "employee_id": "E-1"})
        if "SELECT resource_type FROM authorization_resources" in sql:
            return _Result(row={"resource_type": self.resource_type})
        raise AssertionError(f"Unexpected resource grant query: {sql}")


def _grantor_context(role="branch_head"):
    return {
        "workspace_authorized": True,
        "workspace_id": "workspace-1",
        "organization_id": "org-1",
        "principal_id": "head-principal" if role == "branch_head" else "manager-principal",
        "role_ids": [role],
        "permissions": ["dataset.manage_acl"] if role in {"branch_head", "organization_owner"} else ["dataset.upload"],
    }


@pytest.mark.parametrize("permissions", [[], ["dataset.create_working_copy"]])
def test_organization_owner_cannot_grant_or_revoke_dataset_copy_access(monkeypatch, permissions):
    db = _GrantDb()
    context = {
        "workspace_authorized": True,
        "workspace_id": "workspace-1",
        "organization_id": "org-1",
        "principal_id": "owner-principal",
        "role_ids": ["organization_owner"],
        "permissions": ["dataset.manage_acl"],
    }
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider, "authorization_context",
        lambda claims, workspace_id: context,
    )

    with pytest.raises(
        supabase_provider.AuthzError,
        match="Only the active Branch Head assigned to this branch",
    ):
        supabase_provider.set_dataset_grant(
            {"uid": "owner-uid", "sub": "owner-uid", "provider": "supabase"},
            "workspace-1", "dataset-1", "employee-uid", permissions,
        )

    assert db.calls == []


@pytest.mark.parametrize(
    "operation",
    ["list_copy_requests", "approve_copy_request"],
)
def test_organization_owner_cannot_review_branch_copy_requests(monkeypatch, operation):
    db = _GrantDb()
    context = {
        "workspace_authorized": True,
        "workspace_id": "workspace-1",
        "organization_id": "org-1",
        "principal_id": "owner-principal",
        "role_ids": ["organization_owner"],
        "permissions": ["dataset.view_original"],
    }
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider, "authorization_context",
        lambda claims, workspace_id: context,
    )

    with pytest.raises(
        supabase_provider.AuthzError,
        match="Only the active Branch Head assigned to a branch",
    ):
        if operation == "list_copy_requests":
            supabase_provider.list_copy_requests(
                {"uid": "owner-uid", "sub": "owner-uid", "provider": "supabase"},
                "workspace-1",
            )
        else:
            supabase_provider.approve_copy_request(
                {"uid": "owner-uid", "sub": "owner-uid", "provider": "supabase"},
                "workspace-1", "request-1", True,
            )

    assert db.calls == []


@pytest.mark.parametrize("resource_type", ["dataset", "working_copy"])
def test_organization_owner_cannot_use_generic_resource_grants_for_dataset_access(
    monkeypatch, resource_type
):
    db = _ResourceGrantDb(resource_type)
    context = {
        "workspace_authorized": True,
        "workspace_id": "workspace-1",
        "organization_id": "org-1",
        "principal_id": "owner-principal",
        "role_ids": ["organization_owner"],
        "permissions": ["users.manage"],
    }
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider, "authorization_context",
        lambda claims, workspace_id: context,
    )

    with pytest.raises(
        supabase_provider.AuthzError,
        match="Only the assigned Branch Head can grant access",
    ):
        supabase_provider.set_resource_grant(
            {"uid": "owner-uid", "sub": "owner-uid", "provider": "supabase"},
            "workspace-1", "resource-1", "employee-uid",
            ["dataset.create_working_copy"] if resource_type == "dataset"
            else ["working_copy.view"],
            required_permission="users.manage",
        )

    assert not any("INSERT INTO resource_grants" in sql for sql, _ in db.calls)


def test_organization_owner_cannot_assign_working_copies(monkeypatch):
    db = _GrantDb()
    context = {
        "workspace_authorized": True,
        "workspace_id": "workspace-1",
        "organization_id": "org-1",
        "principal_id": "owner-principal",
        "role_ids": ["organization_owner"],
        "permissions": ["users.manage"],
    }
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider, "authorization_context",
        lambda claims, workspace_id: context,
    )

    with pytest.raises(
        supabase_provider.AuthzError,
        match="Only the assigned Branch Head can assign working copies",
    ):
        supabase_provider.assign_working_copy(
            {"uid": "owner-uid", "sub": "owner-uid", "provider": "supabase"},
            "workspace-1", "copy-1", "employee-uid",
        )

    assert db.calls == []


@pytest.mark.parametrize(
    "action",
    ["working_copy.modify", "working_copy.delete", "working_copy.assign"],
)
def test_organization_owner_cannot_mutate_or_assign_working_copies(monkeypatch, action):
    db = _GrantDb()
    context = {
        "workspace_authorized": True,
        "workspace_id": "workspace-1",
        "organization_id": "org-1",
        "principal_id": "owner-principal",
        "role_ids": ["organization_owner"],
        "permissions": ["working_copy.modify", "working_copy.delete", "working_copy.assign"],
    }
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider, "authorization_context",
        lambda claims, workspace_id: context,
    )

    with pytest.raises(
        supabase_provider.AuthzError,
        match="Organization Owners have read-only oversight",
    ):
        supabase_provider.authorize_working_copy(
            {"uid": "owner-uid", "sub": "owner-uid", "provider": "supabase"},
            "workspace-1", "copy-1", action,
        )

    assert db.calls == []


def test_branch_head_cannot_delegate_original_write_authority(monkeypatch):
    db = _GrantDb()
    context = _grantor_context()
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(supabase_provider, "authorization_context", lambda claims, workspace_id: context)
    with pytest.raises(ValueError, match="Only dataset.create_working_copy"):
        supabase_provider.set_dataset_grant(
            {"uid": "head-uid", "sub": "head-uid", "provider": "supabase"},
            "workspace-1", "dataset-1", "manager-uid", ["dataset.upload_original"],
        )

def test_branch_head_cannot_delegate_original_write_to_other_branch_manager(monkeypatch):
    db = _GrantDb(target_manager_active=False)
    context = _grantor_context()
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(supabase_provider, "authorization_context", lambda claims, workspace_id: context)
    with pytest.raises(ValueError, match="Only dataset.create_working_copy"):
        supabase_provider.set_dataset_grant(
            {"uid": "head-uid", "sub": "head-uid", "provider": "supabase"},
            "workspace-1", "dataset-1", "manager-uid", ["dataset.upload_original"],
        )

def test_manager_cannot_issue_protected_replacement_grants(monkeypatch):
    db = _GrantDb(target_principal="manager-principal")
    context = _grantor_context("manager")
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(supabase_provider, "authorization_context", lambda claims, workspace_id: context)
    with pytest.raises(ValueError, match="Only dataset.create_working_copy"):
        supabase_provider.set_dataset_grant(
            {"uid": "manager-uid", "sub": "manager-uid", "provider": "supabase"},
            "workspace-1", "dataset-1", "manager-uid", ["dataset.upload_original"],
        )

def test_branch_head_cannot_grant_protected_replacement_to_self(monkeypatch):
    db = _GrantDb(target_principal="head-principal")
    context = _grantor_context()
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(supabase_provider, "authorization_context", lambda claims, workspace_id: context)
    with pytest.raises(ValueError, match="Only dataset.create_working_copy"):
        supabase_provider.set_dataset_grant(
            {"uid": "head-uid", "sub": "head-uid", "provider": "supabase"},
            "workspace-1", "dataset-1", "head-uid", ["dataset.upload_original"],
        )

def test_branch_head_can_revoke_protected_replacement_grant(monkeypatch):
    db = _GrantDb()
    context = _grantor_context()
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(supabase_provider, "authorization_context", lambda claims, workspace_id: context)

    result = supabase_provider.set_dataset_grant(
        {"uid": "head-uid", "sub": "head-uid", "provider": "supabase"},
        "workspace-1",
        "dataset-1",
        "manager-uid",
        [],
    )

    assert result is True
    revocation = next(params for sql, params in db.calls if "DELETE FROM resource_grants" in sql)
    assert revocation["target"] == "manager-principal"


def test_branch_head_cannot_create_working_copy_from_another_branch(monkeypatch):
    db = _Db(
        ["branch_head"],
        grant=None,
        branch_locations=["branch-b"],
        location_id="branch-a",
    )
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider,
        "authorization_context",
        lambda claims, workspace_id: _context(["branch_head"]),
    )

    with pytest.raises(supabase_provider.AuthzError, match="outside your Branch Head scope"):
        supabase_provider.authorize_dataset(
            {"uid": "head-1", "sub": "head-1", "provider": "supabase"},
            "workspace-1",
            "dataset-from-branch-a",
            "dataset.create_working_copy",
        )


def test_external_viewer_cannot_create_working_copy_even_with_resource_grant(monkeypatch):
    db = _Db(["external_viewer"], grant=["dataset.create_working_copy"])
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider,
        "authorization_context",
        lambda claims, workspace_id: _context(["external_viewer"]),
    )

    with pytest.raises(supabase_provider.AuthzError, match="read-only"):
        supabase_provider.authorize_dataset(
            {"uid": "viewer-1", "sub": "viewer-1", "provider": "supabase"},
            "workspace-1",
            "dataset-1",
            "dataset.create_working_copy",
        )


def test_external_viewer_can_read_only_an_explicitly_shared_original(monkeypatch):
    db = _Db(["external_viewer"], grant=["dataset.view_original"])
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider,
        "authorization_context",
        lambda claims, workspace_id: _context(["external_viewer"]),
    )

    result = supabase_provider.authorize_dataset(
        {"uid": "viewer-1", "sub": "viewer-1", "provider": "supabase"},
        "workspace-1",
        "dataset-shared",
        "dataset.view_original",
    )

    assert result["authorized"] is True
    assert result["location_id"] == "branch-1"


def test_inactive_external_viewer_cannot_use_stale_member_role_grant(monkeypatch):
    # The database test double still reports an old role row, but authorization_context
    # no longer includes External Viewer because its assignment is inactive or out of scope.
    db = _Db(["external_viewer"], grant=["dataset.view_original"])
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider,
        "authorization_context",
        lambda claims, workspace_id: _context([]),
    )

    with pytest.raises(
        supabase_provider.AuthzError,
        match="Only a Manager, Branch Head, Organization Owner",
    ):
        supabase_provider.authorize_dataset(
            {"uid": "stale-viewer-1", "sub": "stale-viewer-1", "provider": "supabase"},
            "workspace-1",
            "dataset-stale-viewer",
            "dataset.view_original",
        )


@pytest.mark.parametrize('role,expected', [(None, True), ('team_lead', True), ('manager', False)])
def test_optional_branch_role_is_typed_and_scoped(monkeypatch, role, expected):
    import sqlite3
    from contextlib import closing

    class BranchDb:
        def __enter__(self):
            return self

        def __exit__(self, *args):
            return False

        def execute(self, statement, params):
            sql = str(statement)
            # psycopg sends a NULL without a type. Its first use must have a type.
            assert 'CAST(:role_id AS TEXT) IS NULL' in sql
            return _Result(scalar=db.execute(sql, params).fetchone())

    with closing(sqlite3.connect(':memory:')) as db:
        db.executescript("""
            CREATE TABLE organizational_assignments AS SELECT 'org' organization_id,
                'lead' principal_id, 'team_lead' role_id, 'east' location_id, 'active' status;
            CREATE TABLE member_roles AS SELECT organization_id, principal_id, role_id FROM organizational_assignments;
            CREATE TABLE organization_members AS SELECT organization_id, principal_id, 'ws' workspace_id, status FROM organizational_assignments;
            CREATE TABLE locations AS SELECT organization_id, location_id, status FROM organizational_assignments;
        """)
        monkeypatch.setattr(supabase_provider, 'SessionLocal', BranchDb)
        check = supabase_provider._has_active_branch_assignment
        assert check('org', 'ws', 'lead', 'east', role_id=role) is expected
        assert not check('org', 'ws', 'lead', 'west', role_id=role)
        assert not check('org', 'other', 'lead', 'east', role_id=role)
        db.execute("UPDATE organizational_assignments SET status='inactive'")
        assert not check('org', 'ws', 'lead', 'east', role_id=role)


@pytest.mark.parametrize('recipient_role', ['team_lead', 'data_analyst'])
def test_head_assigns_and_revokes_only_the_direct_snapshot(monkeypatch, recipient_role):
    class CopyDb(_GrantDb):
        def execute(self, statement, params=None):
            sql = str(statement)
            if 'working_copy_assignments' in sql:
                self.calls.append((sql, params))
                return _Result()
            return super().execute(statement, params)

    db = CopyDb(target_principal='recipient')
    copies = []
    monkeypatch.setattr(supabase_provider, 'SessionLocal', _SessionFactory(db))
    monkeypatch.setattr(supabase_provider, 'authorization_context', lambda *_: _grantor_context())
    monkeypatch.setattr(supabase_provider, '_active_assigned_role_rows_for_scope',
                        lambda conn, org, ws, actor: [{'location_id': 'branch-1',
                            'role_id': 'branch_head' if actor == 'head-principal' else recipient_role}])

    def pin(claims, workspace, dataset, copy_id, version, **kwargs):
        assert kwargs['db'] is db and (workspace, dataset, version) == ('workspace-1', 'dataset-1', None)
        copies.append(copy_id)
        return {'working_copy_id': copy_id}

    monkeypatch.setattr(supabase_provider, 'create_working_copy', pin)
    args = ({'uid': 'head'}, 'workspace-1', 'dataset-1', 'recipient-uid')
    assert supabase_provider.set_dataset_grant(*args, ['dataset.create_working_copy'])
    assert len(copies) == 1 and copies[0].startswith('wc_dg_')
    assert [p['audit_action'] for sql, p in db.calls if 'INSERT INTO audit_events' in sql] == [
        'dataset.copy_grant.create']
    assignments = [p for sql, p in db.calls if 'INSERT INTO working_copy_assignments' in sql]
    assert assignments == [{'copy': copies[0], 'org': 'org-1', 'target': 'recipient', 'actor': 'head-principal'}]
    db.calls.clear()
    assert supabase_provider.set_dataset_grant(*args, [])
    assert len(copies) == 1
    assert [p['audit_action'] for sql, p in db.calls if 'INSERT INTO audit_events' in sql] == [
        'dataset.copy_grant.revoke']
    [(statement, params)] = [(s, p) for s, p in db.calls if 'UPDATE working_copy_assignments' in s]
    assert params == {'org': 'org-1', 'dataset': 'dataset-1', 'target': 'recipient'}
    assert "'wc_dg_'" in statement and "status='revoked'" in statement
    assert 'a.principal_id=:target' in statement and 'wc.source_dataset_id=:dataset' in statement
    assert not any('INSERT INTO working_copy_assignments' in s for s, _ in db.calls)


def test_copy_controls_require_two_explicit_manager_approvals_and_live_parent():
    from dataset_storage.copy_controls import _choices

    people = {uid: dict(role=uid, label=uid, assignments={uid}, sections=set(), parents=set())
              for uid in ('branch_head', 'manager', 'team_lead', 'data_analyst', 'organization_owner')}
    rules = {}

    def allow(issuer, who, target, parent=None):
        rules[who, target] = dict(delegate_id=who, issuer_id=issuer, recipient_id=target,
                                  delegate_role=who, recipient_role=target,
                                  parent_issuer=parent, copy_id=None)

    def choices(actor):
        return {(c['kind'], c['delegate'], c['recipient']) for c in _choices(actor, people, rules)}

    head, manager, lead, analyst = 'branch_head', 'manager', 'team_lead', 'data_analyst'
    assert ('delegate', manager, lead) in choices(head)
    assert not choices(manager) and not choices(lead) and not choices(analyst)
    assert not choices('organization_owner')
    allow(head, manager, analyst)
    assert choices(manager) == {('copy', manager, analyst)}
    allow(head, manager, lead)
    assert ('delegate', lead, analyst) in choices(manager)
    allow(manager, lead, analyst, head)
    assert choices(lead) == {('copy', lead, analyst)}
    assert not choices(analyst)
    people[analyst]['parents'] = {'other_supervisor'}
    assert not choices(lead)
    people[analyst]['parents'].clear()
    people[lead]['sections'] = {'one'}
    people[analyst]['sections'] = {'two'}
    assert not choices(lead)
    people[analyst]['sections'] = {'one'}
    assert choices(lead)
    del rules[manager, analyst]
    assert not choices(lead)
    allow(head, lead, analyst)
    assert ('delegate', lead, analyst) not in choices(manager)
    del people[head]
    assert not choices(lead) and not choices(manager)


def test_copy_catalog_handles_are_limited_to_the_caller_and_page():
    from dataset_storage.copy_controls import assigned_catalog

    class Assigned:
        def execute(self, stmt, params):
            assert params == {'org': 'org', 'ws': 'workspace', 'actor': 'member', 'ids': ['visible']}
            sql = str(stmt)
            assert 'a.principal_id=:actor' in sql and "a.status='active'" in sql
            assert 'w.organization_id=:org' in sql and "w.status='active'" in sql
            return self

        def all(self):
            return [('visible', 'wc_dg_authorized')]

    ctx = dict(organization_id='org', workspace_id='workspace', principal_id='member',
               role_ids=['data_analyst'], permissions=['working_copy.view'])
    page = [{'dataset_id': 'visible'}]
    assigned_catalog(Assigned(), ctx, page)
    assert page == [{'dataset_id': 'visible', 'assigned_copy_id': 'wc_dg_authorized'}]
    for role in ['external_viewer', 'organization_owner', 'data_analyst']:
        page = [{'dataset_id': 'visible'}]
        assigned_catalog(None, dict(ctx, role_ids=[role], permissions=[]), page)
        assert page == [{'dataset_id': 'visible'}]


def test_copy_controls_only_exact_post_uses_authenticated_service():
    from firebase_authz.middleware import (
        MANAGED_DATASET_SERVICE_AUTH_POLICY, managed_dataset_route_policy,
    )
    path = '/v1/managed-datasets/sample/copy-controls'
    assert managed_dataset_route_policy('POST', path) == MANAGED_DATASET_SERVICE_AUTH_POLICY
    for verb in ('GET', 'PUT', 'PATCH', 'DELETE'):
        assert managed_dataset_route_policy(verb, path) is None
    for invalid in (path + '/extra', path.replace('sample', ''), path.replace('sample/', '')):
        assert managed_dataset_route_policy('POST', invalid) is None


def test_supervisor_catalog_reuses_only_the_current_private_snapshot():
    from dataset_storage.copy_controls import assigned_catalog

    class Private:
        def execute(self, sql, params):
            assert params['actor'] == 'me'
            if 'dataset_copy_mandates' in str(sql):
                return self
            for boundary in ['created_by_principal_id=:actor', 'w.version=1',
                             'working_copy_assignments', 'other_grant.principal_id<>:actor',
                             "w.status='active'", 'jsonb_exists']:
                assert boundary in str(sql)
            return self

        def all(self):
            return [('source', 'v1', 'wc_owner')]

        def scalars(self):
            return []

    for role in ('manager', 'branch_head'):
        ctx = dict(organization_id='org', workspace_id='ws', principal_id='me',
                   role_ids=[role], permissions=['dataset.create_working_copy', 'working_copy.view'])
        page = [dict(dataset_id='source', status='ready', current_version='v1'),
                dict(dataset_id='source', status='ready', current_version='v2'),
                dict(dataset_id='source', status='failed', current_version='v1')]
        assigned_catalog(Private(), ctx, page)
        assert [row.get('private_copy_id') for row in page] == ['wc_owner', None, None]
        page = [dict(dataset_id='source', status='ready', current_version='v1')]
        assigned_catalog(Private(), dict(ctx, permissions=[]), page)
        assert 'private_copy_id' not in page[0]


@pytest.mark.parametrize('actor,parents,kind,delegate,allow,status', [
    ('branch_head', 0, 'delegate', 'manager', True, 200),
    ('manager', 0, 'copy', 'manager', True, 403),
    ('manager', 1, 'copy', 'manager', True, 200),
    ('manager', 1, 'delegate', 'team_lead', True, 403),
    ('manager', 2, 'delegate', 'team_lead', True, 200),
    ('team_lead', 2, 'copy', 'team_lead', True, 403),
    ('team_lead', 3, 'copy', 'team_lead', True, 200),
    ('team_lead', 3, 'copy', 'team_lead', False, 200),
    ('team_lead', 3, 'delegate', 'manager', True, 403),
    ('team_lead', 4, 'copy', 'team_lead', True, 403),
    ('data_analyst', 3, 'copy', 'team_lead', True, 403),
    ('manager', 2, 'copy', 'team_lead', True, 403),
])
def test_copy_controls_http_scope(monkeypatch, actor, parents, kind, delegate, allow, status):
    """Send HTTP requests through the real FastAPI route and policy with isolated storage."""
    from types import SimpleNamespace

    from fastapi import FastAPI
    from fastapi.testclient import TestClient

    from core import db as core_db
    from dataset_storage import copy_controls, routes, service

    head, manager, lead, analyst = 'branch_head', 'manager', 'team_lead', 'data_analyst'
    people = {uid: dict(role=uid, label=uid, assignments={uid}, sections=set(), parents=set())
              for uid in [head, manager, lead, analyst]}
    rules = []
    writes = []
    resolved = []

    def mandate(issuer, who, target, parent=None):
        rules.append(dict(delegate_id=who, issuer_id=issuer, recipient_id=target,
                          delegate_role=who, recipient_role=target, parent_issuer=parent,
                          copy_id='assigned' if not allow and who == actor else None))

    if parents in (1, 2, 3):
        mandate(head, manager, analyst)
    if parents >= 2:
        mandate(head, manager, lead)
    if parents >= 3:
        mandate(manager, lead, analyst, head)

    class PolicyDb(_Db):
        def execute(self, statement, params=None):
            sql = str(statement)
            if 'SELECT location_id FROM dataset_authorization' in sql:
                return _Result(scalar='branch-1')
            if 'SELECT * FROM dataset_copy_mandates' in sql:
                assert params['actor'] == actor and params['ds'] == 'sample'
                return _Result(scalars=rules)
            if 'INSERT INTO dataset_copy_mandates' in sql or 'INSERT INTO audit_events' in sql:
                writes.append(params)
                return _Result()
            return super().execute(statement, params)

    def context(claims, workspace):
        resolved.append(workspace)
        return dict(_context([actor]), principal_id=actor, permissions=['dataset.manage_acl'],
                    workspace_authorized=workspace == 'workspace-1')

    db = PolicyDb([actor], grant=['dataset.create_working_copy'],
                  manager_locations=['branch-1'], branch_locations=['branch-1'])
    monkeypatch.setattr(core_db, 'SessionLocal', _SessionFactory(db))
    monkeypatch.setattr(supabase_provider, 'SessionLocal', _SessionFactory(db))
    monkeypatch.setattr(supabase_provider, 'authorization_context', context)
    monkeypatch.setattr(service, '_claims', lambda token: {'uid': actor})
    monkeypatch.setattr(copy_controls, '_members', lambda *_: people)
    monkeypatch.setattr(copy_controls.DatasetRepository, 'get_by_id', lambda *_: SimpleNamespace(
        organization_id='org-1', status='ready'))
    monkeypatch.setattr(copy_controls, '_assign', lambda *args: writes.append('grant'))
    monkeypatch.setattr(copy_controls, '_withdraw', lambda *args: writes.append('revoke'))
    app = FastAPI()
    app.include_router(routes.router)
    path = '/v1/managed-datasets/sample/copy-controls'
    payload = dict(kind=kind, delegate=delegate, recipient=analyst, allow=allow,
                   workspace_id='workspace-1')
    with TestClient(app) as client:
        assert client.post(path, json=payload).status_code == 401
        headers = {'Authorization': 'Bearer fixture'}
        assert client.post(path, headers=headers, json=dict(payload, workspace_id='other')).status_code == 403
        assert not writes
        resolved.clear()
        response = client.post(path, headers=headers, json=payload)
        assert response.status_code == status, response.text
        assert resolved == ['workspace-1']
        if status == 403:
            assert not writes
        else:
            assert response.json()['success']
            assert writes[-1]['action'] == 'dataset.copy.' + kind + ('.grant' if allow else '.revoke')
            if kind == 'copy':
                assert writes[0] == ('grant' if allow else 'revoke')


@pytest.mark.parametrize('role,action,status,allowed', [
    ('manager', 'download_request', 'blocked', True),
    ('manager', 'download_approve', 'pending', False),
    ('manager', 'download_revoke', 'approved', False),
    ('manager', 'download_request', 'approved', False),
    ('team_lead', 'download_approve', 'pending', False),
    ('organization_owner', 'download_approve', 'pending', False),
    ('branch_head', 'download_approve', 'blocked', False),
    ('branch_head', 'download_approve', 'pending', True),
    ('branch_head', 'download_deny', 'pending', True),
    ('branch_head', 'download_revoke', 'approved', True),
])
def test_original_download_decisions(role, action, status, allowed):
    from dataset_storage.copy_controls import _export_transition
    assert _export_transition(role, action, status) is allowed


def test_manager_original_export_checks_live_approval(monkeypatch):
    from dataset_storage import copy_controls as controls
    from firebase_authz.service import AuthzError

    people = {'boss': {'role': 'branch_head', 'assignments': {'bh1'}},
              'manager': {'role': 'manager', 'assignments': {'ma1'}}}
    monkeypatch.setattr(controls, '_members', lambda db, params: people)
    context = dict(role_ids=['manager'], workspace_id='w', organization_id='o', principal_id='manager')
    scope = dict(protected_original=True, location_id='branch')
    pending, approvals = controls._export_keys(
        dict(org='o', ws='w', loc='branch', ds='one', version='v1'), people, 'manager')
    active = [approvals['boss']]

    class Session:
        def execute(self, statement, params):
            assert params['actor'] == 'manager'
            return _Result(scalar=entries)

    def download(dataset='one', version='v1', current='v1'):
        controls.require_download(Session(), context, scope, dataset, version, current)

    for entries in ([], [pending], ['dataset.view_original', 'dataset.create_working_copy', 'dataset.upload']):
        with pytest.raises(AuthzError):
            download()
    entries = active
    download()
    with pytest.raises(AuthzError):
        download('other')
    with pytest.raises(AuthzError):
        download(current='v2')
    with pytest.raises(AuthzError):
        download(version='v2', current='v2')
    for key in ('organization_id', 'workspace_id'):
        saved = context[key]
        context[key] = 'different'
        with pytest.raises(AuthzError):
            download()
        context[key] = saved
    scope['location_id'] = 'other'
    with pytest.raises(AuthzError):
        download()
    scope['location_id'] = 'branch'
    people['boss']['assignments'] = {'bh2'}
    with pytest.raises(AuthzError):
        download()
    people['boss']['assignments'] = {'bh1'}
    entries = []
    with pytest.raises(AuthzError):
        download()




def test_team_lead_delegation_lookup_revalidates_active_scoped_members(monkeypatch):
    db = _Db(["team_lead"], grant=[])
    monkeypatch.setattr(supabase_provider, "SessionLocal", _SessionFactory(db))
    monkeypatch.setattr(
        supabase_provider,
        "authorization_context",
        lambda claims, workspace_id: _context(["team_lead"]),
    )

    with pytest.raises(
        supabase_provider.AuthzError,
        match="not been authorized for copying",
    ):
        supabase_provider.authorize_dataset(
            {"uid": "lead-1", "sub": "lead-1", "provider": "supabase"},
            "workspace-1",
            "dataset-1",
            "dataset.create_working_copy",
        )

    delegation_sql = next(query for query in db.queries if "FROM delegations d" in query)
    assert "jsonb_array_elements_text(d.member_principal_ids)" in delegation_sql
    assert "member.status='active'" in delegation_sql
    assert "approved.status='active'" in delegation_sql
    assert "member_assignment.section_id IN" in delegation_sql
