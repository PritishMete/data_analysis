from dataset_storage import routes, service
from datasets.repository import DatasetRepository
from types import SimpleNamespace


DATASET_ID = "550e8400-e29b-41d4-a716-446655440000"


def test_physical_row_iterator_closes_result_when_stream_is_cancelled(monkeypatch):
    class Result:
        def __init__(self):
            self.closed = False

        def mappings(self):
            return self

        def __iter__(self):
            yield {"__row_number": 1, "name": "Alice"}

        def close(self):
            self.closed = True

    result = Result()
    class Column:
        def asc(self):
            return self

    class Columns:
        def __getitem__(self, key):
            return Column()

    db = SimpleNamespace(
        get=lambda model, version_pk: SimpleNamespace(data_table_name="managed_rows"),
        execute=lambda statement: result,
        bind=SimpleNamespace(dialect=SimpleNamespace(name="sqlite")),
    )
    monkeypatch.setattr(
        DatasetRepository,
        "get_columns_for_version",
        lambda self, version_pk: [SimpleNamespace(column_name="name", detected_type="text")],
    )
    monkeypatch.setattr(
        "datasets.physical_table.build_physical_table",
        lambda *args, **kwargs: SimpleNamespace(c=Columns()),
    )
    monkeypatch.setattr(
        "datasets.repository.select",
        lambda table: SimpleNamespace(
            order_by=lambda column: SimpleNamespace(
                execution_options=lambda **kwargs: object()
            )
        ),
    )

    rows = DatasetRepository(db).iter_physical_rows("version-pk")
    next(rows)
    rows.close()

    assert result.closed is True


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


class _IntentDb:
    def commit(self):
        pass

    def rollback(self):
        pass

    def close(self):
        pass


class _IntentRepository:
    dataset = None

    def __init__(self, db):
        self.db = db

    def create_dataset(self, dataset, commit=True):
        self.dataset = dataset
        return dataset

    def get_by_id(self, dataset_id):
        return self.dataset

    def delete_dataset(self, dataset_id):
        self.dataset = None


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


def test_upload_intent_is_server_owned_and_cancelled_without_publishing(monkeypatch):
    repo = _IntentRepository(_IntentDb())
    monkeypatch.setattr(service, "_claims", lambda token: {"uid": "owner-1"})
    monkeypatch.setattr(
        service,
        "_authorize_upload",
        lambda claims, workspace_id, location_id=None: {
            "organization_id": "org-1",
            "workspace_id": workspace_id,
            "principal_id": "owner-1",
            "location_id": location_id or "branch-1",
        },
    )
    monkeypatch.setattr(service, "_authorization_context", lambda claims, workspace_id: {
        "organization_id": "org-1",
        "workspace_id": workspace_id,
        "principal_id": "owner-1",
    })
    monkeypatch.setattr(service, "_recover_stale_processing_uploads", lambda *args, **kwargs: 0)
    monkeypatch.setattr(service, "_find_managed_dataset_upload_conflicts", lambda *args, **kwargs: [])
    monkeypatch.setattr(service, "_register_authorization", lambda *args, **kwargs: None)
    monkeypatch.setattr(service, "DatasetRepository", lambda db: repo)
    monkeypatch.setattr("core.db.SessionLocal", lambda: repo.db)

    intent = service.create_managed_dataset_upload_intent(
        workspace_id="workspace-1",
        token="owner-token",
        filename="sales.csv",
        dataset_name="Sales",
        file_sha256="a" * 64,
        file_size=12,
        location_id="branch-1",
    )

    resource = intent["resource"]
    assert intent["upload_intent_id"] == resource["dataset_id"]
    assert resource["resource_id"] == resource["dataset_id"]
    assert resource["status"] == "processing"
    assert resource["revision_id"].startswith("upload-")
    assert resource["content_sha256"] == "a" * 64
    assert repo.dataset.status == "processing"

    monkeypatch.setattr(service, "_authorize_dataset", lambda *args, **kwargs: {"location_id": "branch-1"})
    monkeypatch.setattr(service, "_unregister_authorization", lambda *args, **kwargs: None)
    monkeypatch.setattr(service, "_audit_safely", lambda *args, **kwargs: None)
    cancelled = service.cancel_managed_dataset_upload_intent(
        workspace_id="workspace-1",
        token="owner-token",
        upload_intent_id=intent["upload_intent_id"],
    )
    assert cancelled == {"dataset_id": resource["dataset_id"], "status": "cancelled"}
    assert repo.dataset.status == "cancelled"

