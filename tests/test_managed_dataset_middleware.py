import pytest
from fastapi import FastAPI, HTTPException
from fastapi.testclient import TestClient

from firebase_authz.middleware import (
    FirebaseAuthorizationMiddleware,
    MANAGED_DATASET_SERVICE_AUTH_POLICY,
    managed_dataset_route_policy,
)


@pytest.mark.parametrize("path", [
    "/v1/managed-datasets/oracle/uploads",
    "/v1/managed-datasets/oracle/uploads/01234567-89ab-cdef-8123-456789abcdef/complete",
])
def test_oracle_uploads_reach_service_authorization_without_resource_header(monkeypatch, path):
    monkeypatch.setenv("INSIGHTFLOW_AUTH_REQUIRED", "true")
    app = FastAPI()
    app.add_middleware(FirebaseAuthorizationMiddleware)
    calls = []

    @app.post(path)
    def guarded_upload():
        calls.append(path)
        raise HTTPException(403, "Service authorization enforced")

    response = TestClient(app).post(path, json={"size": 4})
    assert response.status_code == 403
    assert response.json() == {"detail": "Service authorization enforced"}
    assert calls == [path]


@pytest.mark.parametrize("method,path", [
    ("GET", "/v1/managed-datasets/oracle/uploads"),
    ("DELETE", "/v1/managed-datasets/oracle/uploads/id/complete"),
    ("POST", "/v1/managed-datasets/oracle/uploads/id/unknown"),
    ("POST", "/v1/managed-datasets/oracle/uploads/id/complete/extra"),
])
def test_unknown_oracle_routes_keep_default_policy(method, path):
    assert managed_dataset_route_policy(method, path) is None


@pytest.mark.parametrize("suffix,body", [
    ("", {"size": 4}),
    ("/01234567-89ab-cdef-8123-456789abcdef/complete", {"filename": "sales.csv"}),
])
def test_oracle_handlers_require_authentication(monkeypatch, suffix, body):
    from dataset_storage.routes import router

    monkeypatch.setenv("INSIGHTFLOW_AUTH_REQUIRED", "true")
    app = FastAPI()
    app.add_middleware(FirebaseAuthorizationMiddleware)
    app.include_router(router)
    response = TestClient(app).post("/v1/managed-datasets/oracle/uploads" + suffix, json=body)
    assert response.status_code == 401


def test_oracle_reservation_enforces_branch_permission_before_storage(monkeypatch):
    from dataset_storage import routes, service
    from dataset_storage.oracle_objects import OracleDatasetObjects
    from firebase_authz.service import PermissionDenied

    monkeypatch.setenv("INSIGHTFLOW_AUTH_REQUIRED", "true")
    monkeypatch.setattr(routes, "_workspace", lambda *args: "workspace-1")
    monkeypatch.setattr(service, "_claims", lambda token: {"uid": "principal-1"})

    def deny_branch(*args, **kwargs):
        raise PermissionDenied("Branch permission required")

    def unexpected_storage():
        pytest.fail("Storage must not be opened for an unauthorized branch")

    monkeypatch.setattr(service, "_authorize_upload", deny_branch)
    monkeypatch.setattr(OracleDatasetObjects, "from_environment", unexpected_storage)
    app = FastAPI()
    app.add_middleware(FirebaseAuthorizationMiddleware)
    app.include_router(routes.router)
    response = TestClient(app).post(
        "/v1/managed-datasets/oracle/uploads",
        headers={"Authorization": "Bearer test-only"},
        json={"size": 4},
    )
    assert response.status_code == 403
    assert response.json() == {"detail": "Branch permission required"}


def test_managed_dataset_list_remains_workspace_scoped():
    assert managed_dataset_route_policy("GET", "/v1/managed-datasets") is None


def test_managed_dataset_reads_use_dataset_resource_authorization():
    expected = ("dataset.view_original", True)
    assert managed_dataset_route_policy("GET", "/v1/managed-datasets/ds_123") == expected
    assert managed_dataset_route_policy("GET", "/v1/managed-datasets/ds_123/profile") == expected
    assert managed_dataset_route_policy("GET", "/v1/managed-datasets/ds_123/rows") == expected
    assert managed_dataset_route_policy("GET", "/v1/managed-datasets/ds_123/download") == expected


def test_managed_dataset_uploads_use_grant_aware_service_authorization():
    # Upload handlers verify the bearer identity, active role, branch assignment,
    # and (for Managers) a live exact-branch upload grant in the service layer.
    assert managed_dataset_route_policy("POST", "/v1/managed-datasets") == MANAGED_DATASET_SERVICE_AUTH_POLICY
    assert managed_dataset_route_policy("POST", "/v1/managed-datasets/ds_123/versions") == MANAGED_DATASET_SERVICE_AUTH_POLICY


def test_working_copy_creation_and_dataset_delete_keep_resource_authorization():
    assert managed_dataset_route_policy("POST", "/v1/managed-datasets/ds_123/working-copies") == (
        "dataset.create_working_copy",
        True,
    )
    assert managed_dataset_route_policy("DELETE", "/v1/managed-datasets/ds_123") == (
        "dataset.delete",
        True,
    )

def test_proposal_and_manager_grant_routes_use_their_service_authorization():
    # These handlers validate Supabase identity, active membership, role and
    # exact branch scope themselves. The generic middleware must not treat
    # fixed route names as dataset IDs or require a generic resource header.
    service_authorized = MANAGED_DATASET_SERVICE_AUTH_POLICY
    routes = [
        ("GET", "/v1/managed-datasets/proposals"),
        ("POST", "/v1/managed-datasets/proposals"),
        ("POST", "/v1/managed-datasets/duplicate-check"),
        ("POST", "/v1/managed-datasets/ds_123/proposals"),
        ("POST", "/v1/managed-datasets/proposals/dsp_123/decision"),
        ("GET", "/v1/managed-datasets/upload-grants"),
        ("POST", "/v1/managed-datasets/upload-grants"),
        ("DELETE", "/v1/managed-datasets/upload-grants/mug_123"),
        ("GET", "/v1/managed-datasets/working-copies/wc_123/profile"),
        ("GET", "/v1/managed-datasets/working-copies/wc_123/rows"),
    ]
    for method, path in routes:
        assert managed_dataset_route_policy(method, path) == service_authorized

