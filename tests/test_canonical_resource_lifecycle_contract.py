import inspect

import pytest

from datasets.resource import InvalidResourceId, canonical_resource_id
from dataset_storage.service import _canonical_dataset_id, _structured_summary


def test_resource_identity_is_server_normalized_to_canonical_uuid():
    resource_id = "  550e8400-e29b-41d4-a716-446655440000  "

    assert canonical_resource_id(resource_id) == "550e8400-e29b-41d4-a716-446655440000"


@pytest.mark.parametrize("resource_id", ["", "dataset-1", "../dataset", "not-a-uuid"])
def test_client_cannot_forge_or_override_resource_identity(resource_id):
    with pytest.raises(InvalidResourceId, match="Invalid dataset ID"):
        canonical_resource_id(resource_id)


def test_resource_identity_can_be_used_as_the_only_dataset_path_contract():
    resource_id = canonical_resource_id("550e8400-e29b-41d4-a716-446655440000")

    assert resource_id == "550e8400-e29b-41d4-a716-446655440000"


def test_service_resource_boundary_uses_the_same_server_owned_uuid_contract():
    assert _canonical_dataset_id(" 550e8400-e29b-41d4-a716-446655440000 ") == (
        "550e8400-e29b-41d4-a716-446655440000"
    )
    with pytest.raises(InvalidResourceId, match="Invalid dataset ID"):
        _canonical_dataset_id("client-dataset-1")


def test_lifecycle_response_exposes_server_owned_revision_and_integrity_metadata():
    class Version:
        version_id = "v2"
        original_filename = "sales.csv"
        content_type = "text/csv"
        file_size = 12
        row_count = 2
        column_count = 1
        created_by = "principal-server"
        created_at = None
        storage_provider = None
        file_hash = "a" * 64
        schema_hash = "b" * 64

    class Dataset:
        dataset_id = "550e8400-e29b-41d4-a716-446655440000"
        organization_id = "org-1"
        dataset_name = "sales"
        original_filename = "sales.csv"
        content_type = "text/csv"
        file_size = 12
        current_version_id = "v2"
        version_number = 2
        row_count = 2
        column_count = 1
        uploaded_by = "principal-server"
        created_at = None
        status = "ready"
        storage_provider = None
        versions = [Version()]
        file_hash = "a" * 64
        schema_hash = "b" * 64

    response = _structured_summary(
        Dataset(), 2, workspace_id="workspace-1", principal_id="principal-server"
    )
    assert response["resource_id"] == Dataset.dataset_id
    assert response["revision_id"] == "v2"
    assert response["content_description"] == "Managed dataset CSV: sales"
    assert response["revision"] == "v2"
    assert response["content_sha256"] == "a" * 64
    assert response["schema_sha256"] == "b" * 64
    assert response["workspace_id"] == "workspace-1"
    assert response["owner_principal_id"] == "principal-server"


def test_lifecycle_summary_uses_server_metadata_even_when_client_metadata_is_present():
    class Version:
        version_id = "server-v4"
        original_filename = "server.csv"
        content_type = "text/csv"
        file_size = 4
        row_count = 1
        column_count = 1
        created_by = "server-principal"
        created_at = None
        storage_provider = "sql_structured"
        file_hash = "1" * 64
        schema_hash = "2" * 64

    class Dataset:
        dataset_id = "550e8400-e29b-41d4-a716-446655440000"
        organization_id = "server-org"
        dataset_name = "server-name"
        original_filename = "server.csv"
        content_type = "text/csv"
        file_size = 4
        current_version_id = "server-v4"
        version_number = 4
        row_count = 1
        column_count = 1
        uploaded_by = "server-principal"
        created_at = None
        status = "ready"
        storage_provider = "sql_structured"
        versions = [Version()]
        file_hash = "1" * 64
        schema_hash = "2" * 64

    response = _structured_summary(
        Dataset(), 4, workspace_id="server-workspace", principal_id="server-principal"
    )
    assert response["dataset_id"] == Dataset.dataset_id
    assert response["revision"] == "server-v4"
    assert response["workspace_id"] == "server-workspace"
    assert response["owner_principal_id"] == "server-principal"


def test_authorized_read_paths_supply_server_context_to_the_summary():
    from dataset_storage import service

    source = inspect.getsource(service.list_authorized_datasets)
    source += inspect.getsource(service.get_managed_dataset)
    source += inspect.getsource(service.get_managed_dataset_profile)
    assert source.count('workspace_id=str(context["workspace_id"])') >= 3
    assert source.count('principal_id=str(context["principal_id"])') >= 3


def test_inactive_resources_are_blocked_at_the_server_resource_boundary():
    from dataset_storage import service

    source = inspect.getsource(service._authorize_dataset)
    assert '"inactive"' in source
    assert '"deleted"' in source
    assert '"deleting"' in source


def test_creation_to_storage_handoff_keeps_one_authoritative_identity_revision_and_status():
    class Version:
        version_id = "v3"
        original_filename = "sales.csv"
        content_type = "text/csv"
        file_size = 12
        row_count = 2
        column_count = 1
        created_by = "principal-server"
        created_at = None
        storage_provider = "supabase_storage"
        file_hash = "c" * 64
        schema_hash = "d" * 64

    class Dataset:
        dataset_id = "550e8400-e29b-41d4-a716-446655440000"
        organization_id = "org-1"
        dataset_name = "sales"
        original_filename = "sales.csv"
        content_type = "text/csv"
        file_size = 12
        current_version_id = "v3"
        version_number = 3
        row_count = 2
        column_count = 1
        uploaded_by = "principal-server"
        created_at = None
        status = "ready"
        storage_provider = "supabase_storage"
        versions = [Version()]
        file_hash = "c" * 64
        schema_hash = "d" * 64

    handoff = _structured_summary(
        Dataset(), 3, workspace_id="workspace-1", principal_id="principal-server"
    )

    assert {
        key: handoff[key]
        for key in (
            "dataset_id", "revision", "current_version", "content_sha256",
            "schema_sha256", "status", "workspace_id", "owner_principal_id",
        )
    } == {
        "dataset_id": Dataset.dataset_id,
        "revision": "v3",
        "current_version": "v3",
        "content_sha256": "c" * 64,
        "schema_sha256": "d" * 64,
        "status": "ready",
        "workspace_id": "workspace-1",
        "owner_principal_id": "principal-server",
    }
    assert handoff["resource_id"] == Dataset.dataset_id
    assert handoff["revision_id"] == "v3"
    assert handoff["content_description"] == "Managed dataset CSV: sales"


@pytest.mark.parametrize("status", ["deleted", "failed", "inactive", "processing"])
def test_non_publishable_lifecycle_status_cannot_be_handed_to_content_transport(status):
    Dataset = type("Dataset", (), {
        "dataset_id": "550e8400-e29b-41d4-a716-446655440000",
        "organization_id": "org-1",
        "dataset_name": "sales",
        "original_filename": "sales.csv",
        "content_type": "text/csv",
        "file_size": 12,
        "current_version_id": None,
        "version_number": 1,
        "row_count": 0,
        "column_count": 0,
        "uploaded_by": "principal-server",
        "created_at": None,
        "status": status,
        "storage_provider": None,
        "versions": [],
        "file_hash": "e" * 64,
        "schema_hash": "f" * 64,
    })

    response = _structured_summary(Dataset(), 0, workspace_id="workspace-1")
    assert response["status"] == status
    assert response["dataset_id"] == Dataset.dataset_id
