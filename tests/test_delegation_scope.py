import pytest

from firebase_authz import supabase_provider


class _Result:
    def __init__(self, *, row=None, scalar=None, scalars=None):
        self.row = row
        self.scalar = scalar
        self.scalars = scalars or []

    def mappings(self):
        return self

    def first(self):
        return self.row

    def scalar_one_or_none(self):
        return self.scalar

    def scalars(self):
        return self

    def all(self):
        return self.scalars


class _Db:
    def __init__(self, dataset_location="branch-1", delegation_row=None):
        self.dataset_location = dataset_location
        self.delegation_row = delegation_row or {
            "delegation_id": "dlg-1",
            "team_lead_principal_id": "lead-principal",
            "dataset_ids": ["dataset-1"],
        }
        self.calls = []

    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, statement, params=None):
        sql = str(statement)
        self.calls.append((sql, params or {}))
        if "FROM approved_employees" in sql:
            return _Result(scalar=1)
        if "FROM dataset_authorization" in sql:
            return _Result(row={
                "location_id": self.dataset_location,
                "status": "active",
                "protected_original": True,
            })
        if "FROM authorization_resources" in sql:
            return _Result(scalar=1)
        if "FROM delegations" in sql and "SELECT delegation_id" in sql:
            return _Result(row=self.delegation_row)
        if "SELECT DISTINCT location_id" in sql:
            return _Result(scalars=[self.dataset_location])
        return _Result()


class _Factory:
    def __init__(self, db):
        self.db = db

    def begin(self):
        return self.db


def _assignments(role, location="branch-1", section=None):
    return [{
        "role_id": role,
        "location_id": location,
        "section_id": section,
    }]


def _setup_set(monkeypatch, *, actor_role="branch_head", lead_location="branch-1",
               member_section="section-1", dataset_location="branch-1"):
    db = _Db(dataset_location=dataset_location)
    actor = {"principal_id": "actor-principal", "status": "active", "organization_id": "org-1"}
    lead = {"principal_id": "lead-principal", "status": "active"}
    member = {"principal_id": "member-principal", "status": "active"}
    assignments = {
        "actor-principal": _assignments(actor_role, "branch-1" if actor_role == "branch_head" else None),
        "lead-principal": _assignments("team_lead", lead_location, "section-1"),
        "member-principal": _assignments("employee", "branch-1", member_section),
    }
    monkeypatch.setattr(supabase_provider, "SessionLocal", _Factory(db))
    monkeypatch.setattr(supabase_provider, "_principal_for_claims", lambda *args: actor)
    monkeypatch.setattr(
        supabase_provider, "_principal_for_uid",
        lambda _db, uid, workspace: lead if uid == "lead-uid" else member,
    )
    monkeypatch.setattr(
        supabase_provider, "_active_assigned_role_rows_for_scope",
        lambda _db, _org, _workspace, principal: assignments[principal],
    )
    return db


def test_branch_head_cannot_delegate_to_team_lead_in_another_branch(monkeypatch):
    _setup_set(monkeypatch, lead_location="branch-2")
    with pytest.raises(supabase_provider.AuthzError, match="outside your branch"):
        supabase_provider.set_delegation(
            {"uid": "head", "sub": "head", "provider": "supabase"},
            "workspace-1", "lead-uid", ["member-uid"], ["dataset-1"],
            ["dataset.create_working_copy"], None,
        )


def test_owner_cannot_delegate_a_branch_dataset_to_a_team_lead_in_another_branch(monkeypatch):
    _setup_set(monkeypatch, actor_role="organization_owner", lead_location="branch-1",
               dataset_location="branch-2")
    with pytest.raises(supabase_provider.AuthzError, match="outside the Team Lead's assigned branch"):
        supabase_provider.set_delegation(
            {"uid": "owner", "sub": "owner", "provider": "supabase"},
            "workspace-1", "lead-uid", ["member-uid"], ["dataset-1"],
            ["dataset.create_working_copy"], None,
        )


def test_delegation_rejects_members_outside_the_team_lead_section(monkeypatch):
    _setup_set(monkeypatch, member_section="section-2")
    with pytest.raises(supabase_provider.AuthzError, match="outside the Team Lead's assigned section scope"):
        supabase_provider.set_delegation(
            {"uid": "head", "sub": "head", "provider": "supabase"},
            "workspace-1", "lead-uid", ["member-uid"], ["dataset-1"],
            ["dataset.create_working_copy"], None,
        )


def test_branch_head_can_revoke_delegation_inside_its_branch(monkeypatch):
    db = _Db(dataset_location="branch-1")
    db.delegation_row = {
        "delegation_id": "dlg-1",
        "team_lead_principal_id": "lead-principal",
        "dataset_ids": ["dataset-1"],
    }
    actor = {"principal_id": "actor-principal", "status": "active", "organization_id": "org-1"}
    assignments = {
        "actor-principal": _assignments("branch_head"),
        "lead-principal": _assignments("team_lead", "branch-1", "section-1"),
    }
    monkeypatch.setattr(supabase_provider, "SessionLocal", _Factory(db))
    monkeypatch.setattr(supabase_provider, "_principal_for_claims", lambda *args: actor)
    monkeypatch.setattr(
        supabase_provider, "_active_assigned_role_rows_for_scope",
        lambda _db, _org, _workspace, principal: assignments[principal],
    )

    assert supabase_provider.revoke_delegation(
        {"uid": "head", "sub": "head", "provider": "supabase"},
        "workspace-1",
        "dlg-1",
    ) is True
    assert any("SET status='revoked'" in sql for sql, _ in db.calls)


def test_branch_head_cannot_revoke_delegation_from_another_branch(monkeypatch):
    db = _Db(dataset_location="branch-2")
    db.delegation_row = {
        "delegation_id": "dlg-1",
        "team_lead_principal_id": "lead-principal",
        "dataset_ids": ["dataset-1"],
    }
    actor = {"principal_id": "actor-principal", "status": "active", "organization_id": "org-1"}
    assignments = {
        "actor-principal": _assignments("branch_head"),
        "lead-principal": _assignments("team_lead", "branch-2", "section-2"),
    }
    monkeypatch.setattr(supabase_provider, "SessionLocal", _Factory(db))
    monkeypatch.setattr(supabase_provider, "_principal_for_claims", lambda *args: actor)
    monkeypatch.setattr(
        supabase_provider, "_active_assigned_role_rows_for_scope",
        lambda _db, _org, _workspace, principal: assignments[principal],
    )

    with pytest.raises(supabase_provider.AuthzError, match="outside your Branch Head scope"):
        supabase_provider.revoke_delegation(
            {"uid": "head", "sub": "head", "provider": "supabase"},
            "workspace-1",
            "dlg-1",
        )
