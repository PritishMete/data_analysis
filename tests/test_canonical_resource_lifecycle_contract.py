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
    assert response["revision"] == "v2"
    assert response["content_sha256"] == "a" * 64
    assert response["schema_sha256"] == "b" * 64
    assert response["workspace_id"] == "workspace-1"
    assert response["owner_principal_id"] == "principal-server"
    assert response["resource_id"] == response["dataset_id"]
    assert response["revision_id"] == "v2"
    assert response["content_description"] == "Managed dataset CSV: sales"
