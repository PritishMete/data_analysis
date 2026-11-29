import pytest

from dataset_storage import routes, service


DATASET_ID = "550e8400-e29b-41d4-a716-446655440000"


class _FakeDb:
    def close(self):
        pass


class _FakeVersion:
    version_id = "revision-2"
    status = "ready"
    original_filename = "sales.csv"


class _FakeDataset:
    organization_id = "org-1"


class _FakeColumn:
    def __init__(self, name):
        self.column_name = name


class _FakeRepository:
    def __init__(self, db):
        self.db = db

    def get_by_id(self, dataset_id):
        assert dataset_id == DATASET_ID
        return _FakeDataset()

    def get_version(self, dataset_id, version_id):
        assert dataset_id == DATASET_ID
        assert version_id is None
        return _FakeVersion()

    def get_columns_for_version(self, version_pk):
        assert version_pk == "version-pk"
        return [_FakeColumn("name"), _FakeColumn("value")]

    def get_columns(self, dataset_id):
        raise AssertionError("ready version columns should be used")

    def iter_physical_rows(self, version_pk, batch_size):
        assert version_pk == "version-pk"
        assert batch_size == 5000
        yield {"row_data": {"name": "Alice", "value": 10}}
        yield {"row_data": {"name": "Bob", "value": 20}}


_FakeVersion.version_pk = "version-pk"


def test_actual_owner_download_yields_a_complete_canonical_csv_stream(monkeypatch):
    observed = {}
    monkeypatch.setattr(service, "_claims", lambda token: {"uid": "owner-1"})
    monkeypatch.setattr(
        service,
        "_authorization_context",
        lambda claims, workspace_id: {
            "organization_id": "org-1",
            "workspace_id": workspace_id,
            "principal_id": "owner-1",
        },
    )

    def authorize(claims, workspace_id, dataset_id, action):
        observed["authorization"] = (claims["uid"], workspace_id, dataset_id, action)

    monkeypatch.setattr(service, "_authorize_dataset", authorize)
    monkeypatch.setattr(service, "DatasetRepository", _FakeRepository)
    monkeypatch.setattr("core.db.SessionLocal", lambda: _FakeDb())

    iterator, metadata = service.stream_managed_dataset_csv(
        workspace_id="workspace-1",
        token="owner-token",
        dataset_id=DATASET_ID,
    )

    assert b"".join(iterator) == b"name,value\r\nAlice,10\r\nBob,20\r\n"
    assert metadata == {
        "version_id": "revision-2",
        "original_filename": "sales.csv",
        "dataset_id": DATASET_ID,
    }
    assert observed["authorization"] == (
        "owner-1",
        "workspace-1",
        DATASET_ID,
        "dataset.view_original",
    )


def test_download_response_echoes_the_server_canonical_identity(monkeypatch):
    monkeypatch.setattr(routes, "_workspace", lambda value, authorization: "workspace-1")
    monkeypatch.setattr(routes, "_token", lambda authorization: "owner-token")
    monkeypatch.setattr(
        routes,
        "stream_managed_dataset_csv",
        lambda **kwargs: (
            iter([b"name,value\r\nAlice,10\r\n"]),
            {
                "version_id": "revision-2",
                "original_filename": "sales.csv",
                "dataset_id": DATASET_ID,
            },
        ),
    )

    response = routes.managed_dataset_download(
        f" {DATASET_ID} ",
        authorization="Bearer owner-token",
        workspace_id="workspace-1",
    )

    assert response.headers["X-InsightFlow-Dataset-ID"] == DATASET_ID
    assert response.headers["X-InsightFlow-Version"] == "revision-2"

