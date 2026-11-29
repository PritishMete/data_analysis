import pytest

from datasets.resource import InvalidResourceId, canonical_resource_id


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
