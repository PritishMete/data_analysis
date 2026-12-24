import pytest

from firebase_authz import supabase_provider


class _Rows:
    def __init__(self, rows):
        self.rows = rows

    def mappings(self):
        return self

    def all(self):
        return self.rows


class _Db:
    def __enter__(self):
        return self

    def __exit__(self, *args):
        return False

    def execute(self, statement, params=None):
        assert "FROM dataset_authorization da" in str(statement)
        return _Rows([
            {
                "dataset_id": "dataset-shared",
                "dataset_name": "Shared",
                "original_filename": "shared.csv",
                "location_id": "branch-1",
                "location_name": "Branch 1",
            },
            {
                "dataset_id": "dataset-private",
                "dataset_name": "Private",
                "original_filename": "private.csv",
                "location_id": "branch-1",
                "location_name": "Branch 1",
            },
        ])


class _Factory:
    def __call__(self):
        return _Db()


@pytest.mark.parametrize(
    ("role", "expected_action", "expected_mode"),
    [
        ("external_viewer", "dataset.view_original", "original"),
        ("analyst", "dataset.create_working_copy", "copy_only"),
    ],
)
def test_catalog_uses_role_specific_access_and_filters_unauthorized_resources(
    monkeypatch, role, expected_action, expected_mode
):
    monkeypatch.setattr(supabase_provider, "SessionLocal", _Factory())
    monkeypatch.setattr(
        supabase_provider,
        "authorization_context",
        lambda claims, workspace_id: {
            "workspace_authorized": True,
            "organization_id": "org-1",
            "workspace_id": "workspace-1",
            "principal_id": "principal-1",
            "role_ids": [role],
        },
    )
    seen = []

    def authorize(claims, workspace_id, dataset_id, action):
        seen.append((dataset_id, action))
        if dataset_id != "dataset-shared" or action != expected_action:
            raise supabase_provider.AuthzError("not shared")
        return {"authorized": True}

    monkeypatch.setattr(supabase_provider, "authorize_dataset", authorize)

    result = supabase_provider.list_dataset_catalog(
        {"uid": "user-1", "sub": "user-1", "provider": "supabase"},
        "workspace-1",
    )

    assert [item["dataset_id"] for item in result] == ["dataset-shared"]
    assert result[0]["access_mode"] == expected_mode
    assert seen == [
        ("dataset-shared", expected_action),
        ("dataset-private", expected_action),
    ]
