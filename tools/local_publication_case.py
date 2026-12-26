"""Disposable local Auth workflow. The storage SDK transport writes to a temporary directory."""
from types import SimpleNamespace

from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import text


class LocalBucket:
    fail_delete = False

    def __init__(self, root):
        self.root = root.resolve()

    def from_(self, name):
        return self

    def target(self, key):
        path = (self.root / key).resolve()
        assert path.is_relative_to(self.root)
        return path

    def upload(self, *, file, path, file_options):
        target = self.target(path)
        target.parent.mkdir(parents=True, exist_ok=True)
        with target.open("xb") as dest:
            dest.write(file.read())

    def download(self, key):
        return self.target(key).read_bytes()

    def remove(self, keys):
        if self.fail_delete:
            raise OSError("disposable archive failure")
        for key in keys:
            self.target(key).unlink()


def verify_publication(engine, monkeypatch, tmp_path, signup, headers, head, owner, viewer):
    from dataset_storage.provider import SupabaseDatasetStorageProvider
    from dataset_storage.routes import router

    bucket = LocalBucket(tmp_path / "archive")
    transport = SimpleNamespace(storage=bucket)
    monkeypatch.setattr(SupabaseDatasetStorageProvider, "_client_for_use", lambda self: transport)
    monkeypatch.setenv("INSIGHTFLOW_DATASET_ARCHIVE_ORIGINAL", "true")
    archive = SupabaseDatasetStorageProvider()
    app = FastAPI()
    app.include_router(router)
    manager = signup()
    with engine.begin() as db:
        db.execute(text("""
            INSERT INTO principals(principal_id) VALUES ('review-manager');
            INSERT INTO organization_members(organization_id,workspace_id,principal_id,employee_id)
              VALUES ('org-a','workspace-a','review-manager','EMP-R');
            INSERT INTO member_roles(organization_id,principal_id,role_id)
              VALUES ('org-a','review-manager','manager');
            INSERT INTO organizational_assignments(assignment_id,organization_id,principal_id,
              location_id,role_id,status) VALUES ('assignment-r','org-a','review-manager','branch-a','manager','active');
        """))
        db.execute(text("INSERT INTO identity_bindings(provider,provider_subject,principal_id) "
                        "VALUES ('supabase',:subject,'review-manager')"), {"subject": manager["user"]["id"]})

    def snapshot():
        tables = ("datasets", "dataset_versions", "dataset_authorization", "resource_grants",
                  "working_copy_authorization", "working_copy_assignments", "dataset_copy_mandates",
                  "dataset_change_proposals", "manager_dataset_upload_grants", "audit_events",
                  "organization_members", "organizational_assignments")
        with engine.connect() as db:
            rows = {name: db.execute(text(f"SELECT to_jsonb(t)::text FROM {name} t ORDER BY 1")).scalars().all()
                    for name in tables}
            for name in db.scalars(text("SELECT tablename FROM pg_tables WHERE schemaname='managed_data'")):
                table = db.dialect.identifier_preparer.quote(name)
                rows["managed_data." + name] = db.exec_driver_sql(
                    f"SELECT to_jsonb(t)::text FROM managed_data.{table} t ORDER BY 1").scalars().all()
        return rows, {path: path.read_bytes() for path in bucket.root.rglob("*.csv")}

    def call(actor, method, suffix, expected=200, **kwargs):
        before = snapshot() if expected in (401, 403) else None
        print("CHECK publication start", method, suffix.split("/")[-1][:12])
        response = client.request(method, "/v1/managed-datasets" + suffix,
                                  headers=headers(actor) if actor else {}, **kwargs)
        print("CHECK publication result", expected, response.status_code)
        assert response.status_code == expected
        if before is not None:
            assert snapshot() == before
        return response

    def files(value):
        return {"file": ("publication.csv", f"amount\n{value}\n".encode(), "text/csv")}

    def stored(version):
        return archive.download(organization_id="org-a", dataset_id=identifier, version_id=version)

    def current():
        with engine.connect() as db:
            return db.scalar(text("SELECT current_version_id FROM datasets WHERE dataset_id=:id"),
                             {"id": identifier})

    with TestClient(app) as client:
        for actor, status in ((None, 401), (owner, 403)):
            call(actor, "POST", "", status, files=files(10))
        created = call(head, "POST", "", files=files(10)).json()["dataset"]
        identifier = created["dataset_id"]
        path = "/" + identifier
        first = created["current_version"]
        assert current() == first and stored(first) == files(10)["file"][1]
        call(owner, "POST", path + "/versions", 403, files=files(20))
        second = call(head, "POST", path + "/versions", files=files(20)).json()["dataset"]["current_version"]
        assert current() == second != first
        assert stored(second) == files(20)["file"][1] and stored(first) == files(10)["file"][1]
        assert call(head, "GET", path + "/download").content.splitlines() == [b"amount", b"20"]

        grant = call(head, "POST", "/upload-grants", json={
            "manager_principal_id": "review-manager", "location_id": "branch-a"}).json()["grant"]
        for approve, value in ((False, 30), (True, 40)):
            pending = call(manager, "POST", path + "/proposals", files=files(value)).json()["proposal"]
            assert pending["status"] == "pending" and current() == second
            decision = "/proposals/" + pending["proposal_id"] + "/decision"
            for actor in (manager, owner):
                call(actor, "POST", decision, 403, json={"approve": approve})
            result = call(head, "POST", decision, json={"approve": approve}).json()
            expected = "approved" if approve else "rejected"
            assert result["status"] == expected
            with engine.connect() as db:
                assert db.scalar(text("SELECT status FROM dataset_change_proposals WHERE proposal_id=:id"),
                                 {"id": pending["proposal_id"]}) == expected
            assert (current() != second) == approve
            content = call(head, "GET", path + "/download").content.splitlines()
            assert content == [b"amount", b"40" if approve else b"20"]
        call(head, "DELETE", "/upload-grants/" + grant["grant_id"])
        copy = call(head, "POST", path + "/working-copies").json()["working_copy"]
        copy_id = copy["working_copy_id"]
        for suffix in ("/profile", "/rows"):
            route = "/working-copies/" + copy_id + suffix
            call(None, "GET", route, 401)
            call(viewer, "GET", route, 403)
            body = call(head, "GET", route).json()
            assert body["working_copy_id"] == copy_id and body["row_count"] == 1
            if suffix == "/profile":
                assert body["column_names"] == ["amount"] and str(body["preview"][0][0]) == "40"
            else:
                assert str(body["rows"][0]["row_data"]["amount"]) == "40"
        call(manager, "DELETE", path, 403)
        call(owner, "DELETE", path, 403)
        before = snapshot()
        bucket.fail_delete = True
        call(head, "DELETE", path, 500)
        bucket.fail_delete = False
        assert snapshot() == before
        call(head, "DELETE", path)
        assert not snapshot()[1]
        with engine.connect() as db:
            assert db.scalar(text("SELECT status FROM datasets WHERE dataset_id=:id"),
                             {"id": identifier}) == "deleted"
        print("CHECK publication complete")
