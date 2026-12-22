from sqlalchemy import event, text

from dataset_storage.service import _find_managed_dataset_upload_conflicts
from datasets.models import Dataset, DatasetVersion
from datasets.repository import DatasetRepository


def test_duplicate_lookup_combines_matches_and_keeps_branch_privacy(db_session):
    db = db_session
    db.execute(text("""CREATE TABLE dataset_authorization (
        organization_id TEXT, dataset_id TEXT, location_id TEXT,
        status TEXT, protected_original BOOLEAN)"""))
    db.execute(text("""CREATE TABLE dataset_change_proposals (
        organization_id TEXT, dataset_id TEXT, location_id TEXT,
        dataset_kind TEXT, status TEXT)"""))
    for key, name, digest, status in (
        ("a", " Sales ", "x", "ready"),
        ("b", "Archive", "y", "ready"),
        ("c", "Private", "x", "ready"),
        ("d", "Ignored", "x", "deleted"),
        ("e", "Inactive", "x", "failed"),
        ("f", "Import", "x", "processing"),
    ):
        db.add(Dataset(
            dataset_id=key, organization_id="org", dataset_name=name,
            file_hash=digest, status=status, schema_hash="schema", source_type="csv",
        ))
        db.execute(text("""INSERT INTO dataset_authorization
            VALUES ('org', :key, :branch, 'active', TRUE)"""),
            {"key": key, "branch": "other" if key == "c" else "local"})
    for key in ("a", "b"):
        for number in (1, 2):
            db.add(DatasetVersion(
                dataset_id=key, version_number=number, version_id=str(number),
                status="ready", file_hash="x", original_filename="example.csv",
            ))
    db.flush()
    statements = []
    event.listen(db.connection(), "before_cursor_execute",
                 lambda conn, cursor, sql, *args: statements.append(sql))
    repo = DatasetRepository(db)
    args = dict(organization_id="org", context={"location_id": "local"}, file_sha256="x")
    result = _find_managed_dataset_upload_conflicts(repo, dataset_name="sales", **args)
    # One query for names, current and historical content, plus two privacy checks.
    assert len(statements) == 3
    assert result[0]["dataset_id"] == "a"
    assert {row["dataset_id"]: row["reasons"] for row in result} == {
        "a": ["name", "content"], "b": ["content"],
        "f": ["content", "upload_in_progress"], None: ["content_outside_branch"],
    }
    assert len(result) == 4
    assert "Private" not in str(result)
    assert _find_managed_dataset_upload_conflicts(repo, dataset_id="b", **args)[0]["dataset_id"] == "b"
    assert _find_managed_dataset_upload_conflicts(
        repo, dataset_name="unrelated", **{**args, "file_sha256": "z"},
    ) == []


def test_preflight_recovery_filters_stale_candidates_by_name_or_content():
    from unittest.mock import MagicMock

    from dataset_storage.service import _recover_stale_processing_uploads

    repo = MagicMock()
    repo.db.bind.dialect.name = "postgresql"
    repo.db.execute.return_value.all.return_value = []
    _recover_stale_processing_uploads(
        repo, "org", location_id="branch", file_sha256="abc", dataset_name=" Test ",
    )
    query = repo.db.execute.call_args.args[0]
    sql = str(query)
    assert "dataset_versions.file_hash =" in sql
    assert "datasets.file_hash =" in sql
    assert "lower(trim(datasets.dataset_name)) =" in sql
    assert "recovery_location_id" in sql
    assert {"abc", "test", "branch"}.issubset(query.compile().params.values())
