"""Exercise the metadata router with the production middleware and an isolated registry."""
import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from core.db import get_db
from datasets.models import Dataset, DatasetColumn, DatasetVersion
from firebase_authz import middleware, supabase_provider
from firebase_authz.service import AuthzError
from schema_intelligence import routes
from schema_intelligence.models import DatasetRelationship


@pytest.fixture
def metadata_client(monkeypatch, db_session):
    monkeypatch.setenv("INSIGHTFLOW_AUTH_REQUIRED", "true")
    monkeypatch.setenv("AUTHN_PROVIDER_MODE", "supabase")
    monkeypatch.setenv("AUTHZ_PERSISTENCE_PROVIDER", "supabase")
    claims = {"uid": "reader", "provider": "supabase", "email_verified": True}
    monkeypatch.setattr(middleware, "verify_supabase_access_token", lambda *a, **kw: claims)

    def workspace_check(identity, workspace, action, resource):
        assert identity == claims and workspace == "workspace"
        assert action == "analysis.run" and resource is None
        return {"authorized": True}

    def original_check(identity, workspace, dataset, action):
        assert identity == claims and workspace == "workspace"
        assert action == "dataset.view_original"
        if dataset not in {"original", "shared", "legacy"}:
            raise AuthzError("Access denied")
        return {"authorized": True}

    monkeypatch.setattr(supabase_provider, "authorize", workspace_check)
    monkeypatch.setattr(routes, "_authorize_dataset", original_check)
    app = FastAPI()
    app.add_middleware(middleware.FirebaseAuthorizationMiddleware)
    app.include_router(routes.schema_intelligence_router)
    app.dependency_overrides[get_db] = lambda: db_session
    with TestClient(app) as client:
        client.headers.update({"Authorization": "Bearer test", "X-InsightFlow-Workspace-ID": "workspace"})
        yield client


@pytest.mark.parametrize("view", ["roles", "candidates", "duplicate-columns", "relationships"])
def test_metadata_requires_permission_on_the_named_dataset(metadata_client, view):
    response = metadata_client.get(f"/v2/schema-intelligence/private/{view}")
    assert response.status_code == 404


def test_metadata_requires_sign_in(metadata_client):
    del metadata_client.headers["Authorization"]
    assert metadata_client.get("/v2/schema-intelligence/original/roles").status_code == 401


def test_relationships_require_visibility_of_both_datasets(metadata_client, db_session):
    for source, target in [("original", "shared"), ("original", "private"), ("private", "original")]:
        db_session.add(DatasetRelationship(source_dataset_id=source, target_dataset_id=target,
                                           source_column="a", target_column="b", confidence=0.9))
    db_session.commit()
    response = metadata_client.get("/v2/schema-intelligence/original/relationships")
    assert response.status_code == 200
    assert [(r["source_dataset_id"], r["target_dataset_id"]) for r in response.json()] == [
        ("original", "shared")
    ]


@pytest.mark.parametrize("dataset_id, current", [("original", "v1"), ("legacy", None)])
def test_roles_show_only_published_columns_and_visible_evidence(metadata_client, db_session, dataset_id, current):
    db_session.add(Dataset(dataset_id=dataset_id, organization_id="org", dataset_name="example",
                           schema_hash="s", file_hash="f", source_type="csv", current_version_id=current))
    if current:
        db_session.add(DatasetVersion(dataset_id=dataset_id, version_pk="published", version_id=current,
                                      version_number=1, file_hash="f", original_filename="example.csv", status="ready"))
    db_session.add(DatasetVersion(dataset_id=dataset_id, version_pk="candidate", version_id="p1",
                                  version_number=2, file_hash="g", original_filename="example.csv"))
    db_session.flush()
    for name, target in [("visible_fk", "shared"), ("hidden_fk", "private")]:
        db_session.add(DatasetColumn(dataset_id=dataset_id, column_name=name, detected_type="int",
                                     version_pk="published" if current else None, inferred_role="foreign_key",
                                     inferred_role_confidence=0.9,
                                     inferred_role_evidence={"target_dataset_id": target, "target_column": "ref"}))
    db_session.add(DatasetColumn(dataset_id=dataset_id, column_name="draft", version_pk="candidate", detected_type="int"))
    db_session.commit()
    response = metadata_client.get(f"/v2/schema-intelligence/{dataset_id}/roles")
    assert response.status_code == 200
    columns = {column["column_name"]: column for column in response.json()}
    assert set(columns) == {"visible_fk", "hidden_fk"}
    assert columns["visible_fk"]["inferred_role_evidence"]["target_dataset_id"] == "shared"
    assert columns["hidden_fk"]["inferred_role"] is None
    assert columns["hidden_fk"]["inferred_role_confidence"] is None
    assert columns["hidden_fk"]["inferred_role_evidence"] is None
