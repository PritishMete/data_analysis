"""Private test case for local_session_check.py. No external provider calls."""
import os
import re
import secrets
import sys
import threading
from concurrent.futures import ThreadPoolExecutor
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from urllib.parse import urlparse

import httpx
from fastapi import FastAPI, Response
from fastapi.testclient import TestClient
from sqlalchemy import text
from sqlalchemy.orm import sessionmaker

if os.environ.get("IF_DISPOSABLE_AUTH_CHECK") != "1":
    raise RuntimeError("Use tools/local_session_check.py with disposable containers")

sys.path.insert(0, str(Path("tests").resolve()))
from test_authz_assignment_index_postgres import postgres_engine, _seed_manager_assignments, runner


def test_session(postgres_engine, monkeypatch, tmp_path):
    from firebase_authz import management_routes, routes, supabase_provider as provider, management_domain

    origin = os.environ["SUPABASE_URL"]
    assert urlparse(origin).hostname == "127.0.0.1"
    runner.apply_pending(postgres_engine)
    _seed_manager_assignments(postgres_engine)
    sessions = sessionmaker(bind=postgres_engine)
    monkeypatch.setattr(provider, "SessionLocal", sessions)
    monkeypatch.setattr(management_domain, "SessionLocal", sessions)
    print("CHECK local fixture migrated")

    # Standalone Auth has no gateway. Strip only the gateway prefix. Forward the
    # actual status and body unchanged to the application's normal verifier.
    class Gateway(BaseHTTPRequestHandler):
        def log_message(self, *args):
            pass

        def do_GET(self):
            assert self.path in ("/auth/v1/user", "/auth/v1/.well-known/jwks.json")
            # Reuse only the local gateway transport. Every request still
            # reaches real Auth with its own bearer header.
            response = gateway.get(origin + self.path.removeprefix("/auth/v1"),
                                   headers={"Authorization": self.headers.get("Authorization", "")})
            self.send_response(response.status_code)
            self.end_headers()
            self.wfile.write(response.content)

    def token(path, payload):
        with httpx.Client(trust_env=False) as client:
            response = client.post(origin + path, json=payload)
        print("CHECK auth", path.split("?")[0], response.status_code)
        response.raise_for_status()
        return response.json()

    def signup():
        return token("/signup", {"email": secrets.token_hex(8) + "@example.com",
                                 "password": secrets.token_urlsafe(32)})

    def refresh(session):
        result = token("/token?grant_type=refresh_token", {"refresh_token": session["refresh_token"]})
        assert result["refresh_token"] != session["refresh_token"]
        assert result["user"]["id"] == session["user"]["id"]
        return result

    owner, member = signup(), signup()
    with postgres_engine.begin() as db:
        db.execute(text("""INSERT INTO identity_bindings(provider,provider_subject,principal_id)
            VALUES ('supabase',:owner,'person-a'),('supabase',:member,'person-b')"""),
            {"owner": owner["user"]["id"], "member": member["user"]["id"]})
        db.execute(text("""INSERT INTO member_roles(organization_id,principal_id,role_id)
            VALUES ('org-a','person-a','organization_owner'), ('org-a','person-b','branch_head');
            UPDATE organizational_assignments SET role_id='organization_owner', location_id=NULL
              WHERE assignment_id='assignment-a';
            UPDATE organizational_assignments SET role_id='branch_head' WHERE assignment_id='assignment-b';
            INSERT INTO authorization_resources(organization_id,resource_id,resource_type,owner_principal_id)
              VALUES ('org-a','dataset-a','dataset','person-b');
            INSERT INTO dataset_authorization(organization_id,dataset_id,owner_principal_id,location_id)
              VALUES ('org-a','dataset-a','person-b','branch-a');
            INSERT INTO resource_grants(organization_id,resource_id,principal_id,permissions)
              VALUES ('org-a','dataset-a','person-b',
                '["data.view","worksheet.modify","worksheet.create","operation.undo.own","history.view"]');
            INSERT INTO organizations(organization_id,name,created_by_principal_id)
              VALUES ('org-z','Separate','person-a');
            INSERT INTO workspaces(workspace_id,organization_id) VALUES ('workspace-z','org-z');
            INSERT INTO invitations(invitation_id,organization_id,email,employee_id,role_id,location_id)
              VALUES ('first','org-a','first@example.test','EMP-X','manager','branch-a'),
                     ('pending','org-a','second@example.test','EMP-Y','manager','branch-a');
        """))
    app = FastAPI()
    app.include_router(routes.router)
    app.include_router(management_routes.router)
    api = TestClient(app)

    def headers(session):
        return {"Authorization": "Bearer " + session["access_token"],
                "X-InsightFlow-Workspace-ID": "workspace-a"}

    def pending_mailbox():
        recipient = signup()
        path = "/v1/authz/invitations/pending"
        with postgres_engine.begin() as db:
            db.execute(text("""INSERT INTO invitations
                (invitation_id,organization_id,email,role_id,location_id,status,expires_at)
                VALUES ('mail-live','org-a',:email,'manager','branch-a','invited',now()+interval '1 hour'),
                       ('mail-old','org-a',:email,'manager','branch-a','invited',now()-interval '1 hour')
            """), {"email": recipient["user"]["email"]})

        def snapshot():
            with postgres_engine.connect() as db:
                return [db.execute(text(f"SELECT to_jsonb(t)::text FROM {table} t ORDER BY 1")).scalars().all()
                        for table in ("invitations", "organization_members", "audit_events")]

        before = snapshot()
        assert api.get(path).status_code == 401
        for user, expected in ((owner, []), (member, []), (recipient, ["mail-live"])):
            response = api.get(path, headers=headers(user))
            assert response.status_code == 200
            assert [r["invitation_id"] for r in response.json()["invitations"]] == expected
        assert before == snapshot()
        with postgres_engine.begin() as db:
            db.execute(text("UPDATE invitations SET status='revoked' WHERE invitation_id='mail-live'"))
        before = snapshot()
        response = api.get(path, headers=headers(recipient))
        assert response.status_code == 200 and response.json()["invitations"] == []
        assert before == snapshot()
        print("CHECK invitation mailbox complete")

    def denied_section(session, expected=403, *, workspace="workspace-a", **extra):
        body = {"location_id": "branch-a", "name": "Denied section", **extra}
        auth = headers(session) if session else {}
        auth["X-InsightFlow-Workspace-ID"] = workspace
        before = state()
        response = api.post("/v1/authz/management/sections", headers=auth, json=body)
        print("CHECK section contract", expected, response.status_code)
        assert response.status_code == expected
        assert state() == before

    def self_reads(session, status):
        for route in ("me", "membership"):
            path = "/v1/authz/" + route
            for mode in ("anonymous", "other", "own"):
                request_headers = headers(session)
                if mode == "anonymous":
                    del request_headers["Authorization"]
                elif mode == "other":
                    request_headers["X-InsightFlow-Workspace-ID"] = "workspace-z"
                result = api.get(path, headers=request_headers)
                print("CHECK self", route, mode, status, result.status_code)
                if mode == "anonymous":
                    assert result.status_code == 401
                elif mode == "other" and route == "membership":
                    assert result.status_code == 403
                else:
                    assert result.status_code == 200
                    data = result.json()
                    if mode == "other":
                        assert data["membership_status"] == "none"
                        assert data["organization_id"] is None and data["principal_id"] is None
                        assert not data["workspace_authorized"] and not data["permissions"]
                        assert not data["role_ids"] and not data["workspaces"]
                    else:
                        assert data["membership_status"] == status
                        if status == "active":
                            assert data["organization_id"] == "org-a"
                            assert data["workspace_id"] == "workspace-a"
                            assert "branch_head" in data["role_ids"]
                        elif route == "me":
                            assert not data["workspace_authorized"] and not data["permissions"]

    def dispatch_matrix(session, expected, workspace="workspace-a"):
        from firebase_authz.middleware import FirebaseAuthorizationMiddleware
        from test_http_authorization_inventory import _rows

        # Run the actual verifier and provider. Never invoke downstream mutations.
        probe = FastAPI()
        probe.add_middleware(FirebaseAuthorizationMiddleware)

        @probe.api_route("/{rest:path}", methods=["GET", "POST", "PATCH", "PUT", "DELETE"])
        def reached():
            return Response(status_code=204)

        def verify(row):
            method, template, _, gate = row
            context = headers(session)
            context["X-InsightFlow-Workspace-ID"] = workspace
            if gate.endswith("+ resource"):
                context["X-InsightFlow-Resource-ID"] = "dataset-a"
            path = re.sub(r"{[^}]+}", "dataset-a", template)
            result = client.request(method, path, headers=context)
            if result.status_code != expected:
                print("CHECK unexpected", method, template, result.status_code, expected)
                raise AssertionError("Unexpected middleware outcome")
            if expected == 403:
                assert result.json()["detail"] == "Permission denied."

        rows = [row for row in _rows() if row[-1] not in {"handler", "public"}]
        with TestClient(probe) as client, ThreadPoolExecutor(max_workers=4) as pool:
            checked = len(list(pool.map(verify, rows)))
        print("CHECK middleware", checked, workspace, expected)
        assert checked == 90

    def analytics_workflows():
        from core import db as core_db
        from datasets.models import Dataset
        from firebase_authz.middleware import FirebaseAuthorizationMiddleware
        from memory_engine.routes import memory_engine_router
        from plan_cache.models import PlanCacheInvalidation
        from plan_cache.routes import plan_cache_router
        from query_history.models import QueryHistory
        from query_history.routes import query_history_router
        from sql_cache.routes import sql_cache_router

        monkeypatch.setattr(core_db, "SessionLocal", sessions)
        for model in (Dataset, QueryHistory, PlanCacheInvalidation):
            model.__table__.create(postgres_engine, checkfirst=True)
        with sessions.begin() as db:
            db.add(Dataset(dataset_id="dataset-a", organization_id="org-a", dataset_name="Local",
                           file_hash="a" * 64, schema_hash="b" * 64, source_type="csv"))
        application = FastAPI()
        application.add_middleware(FirebaseAuthorizationMiddleware)
        for router in (query_history_router, memory_engine_router, sql_cache_router, plan_cache_router):
            application.include_router(router)
        auth = {**headers(member), "X-InsightFlow-Resource-ID": "dataset-a"}
        foreign = {**auth, "X-InsightFlow-Workspace-ID": "workspace-z"}

        def observed():
            with postgres_engine.connect() as db:
                return (db.execute(text("SELECT * FROM query_history ORDER BY id")).all(),
                        db.execute(text("SELECT * FROM plan_cache_invalidations ORDER BY id")).all(),
                        state())

        with TestClient(application) as client:
            def run(method, path, **kwargs):
                before = observed()
                for actor, status in (({}, 401), (foreign, 403)):
                    response = client.request(method, "/v2/" + path, headers=actor, **kwargs)
                    assert response.status_code == status
                    assert observed() == before
                print("CHECK analytics starting", path)
                response = client.request(method, "/v2/" + path, headers=auth, **kwargs)
                print("CHECK analytics", path, response.status_code)
                assert response.status_code == 200
                return response.json()

            scope = {"organization_id": "org-a", "dataset_id": "dataset-a"}
            query = dict(scope, user_query="total sales")
            logged = run("POST", "query-history", json=dict(query, intent="sum",
                         generated_sql="SELECT 1", python_pipeline={"operation": "sum"}))
            identifier = logged["id"]
            assert logged["schema_hash"] == "b" * 64
            for path in ("query-history", "query-history/training-export"):
                result = run("GET", path)
                assert [item["id"] for item in result] == [identifier]
            saved = run("PATCH", f"query-history/{identifier}/feedback", json={"feedback_score": 1})
            assert saved["feedback_score"] == 1
            assert run("GET", "memory-engine/ranker-info")["ranker_name"]
            for route in ("similar-query", "best-sql", "best-pipeline"):
                assert run("GET", "memory-engine/" + route, params=query)["hit"]
            feedback = run("PATCH", f"memory-engine/feedback/{identifier}", json={"feedback_score": 2})
            assert feedback["feedback_score"] == 2
            report = run("GET", "memory-engine/training-export", params=dict(scope, format="report"))
            assert report["exported"] and not report["persisted_paths"]
            assert run("GET", "sql-cache/lookup", params=query)["generated_sql"] == "SELECT 1"
            plan = run("GET", "plan-cache/lookup", params={"user_query": "total sales", "dataset_id": "dataset-a"})
            assert plan["outcome"]
            entry = run("POST", "plan-cache/invalidate/query", json={"query_history_id": identifier})
            assert entry["query_history_id"] == identifier
            group = run("POST", "plan-cache/invalidate/scope", json={"dataset_id": "dataset-a"})
            assert group["schema_hash"] == "b" * 64
            assert len(observed()[1]) == 2

    def dataset_workflows():
        from dataset_storage.routes import router
        from dataset_storage import proposals
        monkeypatch.setattr(proposals, "SessionLocal", sessions)
        from datasets.models import Dataset, DatasetColumn, DatasetVersion, DatasetRow
        from firebase_authz.middleware import FirebaseAuthorizationMiddleware
        from schema_intelligence.models import DatasetRelationship, ColumnRoleDetection, DuplicateColumnPair
        from schema_intelligence.routes import schema_intelligence_router

        viewer = signup()
        for model in (DatasetVersion, DatasetRow, DatasetColumn, DatasetRelationship,
                      ColumnRoleDetection, DuplicateColumnPair):
            model.__table__.create(postgres_engine, checkfirst=True)
        with sessions.begin() as db:
            # This prerequisite ships separately from the numbered migrations.
            db.execute(text(Path("dataset_storage/copy_mandates.sql").read_text(encoding="utf-8")))
            dataset = db.get(Dataset, "dataset-a")
            dataset.current_version_id = "v1"
            dataset.row_count = dataset.column_count = 1
            db.add(DatasetVersion(version_pk="local-version", dataset_id="dataset-a",
                                  version_id="v1", version_number=1, status="ready", file_hash="a"*64,
                                  row_count=1, column_count=1, original_filename="local.csv",
                                  data_table_name="local_dataset"))
            db.flush()
            db.execute(text("""CREATE SCHEMA IF NOT EXISTS managed_data;
                               CREATE TABLE managed_data.local_dataset (__row_number BIGINT PRIMARY KEY, sales BIGINT);
                               INSERT INTO managed_data.local_dataset VALUES (1,42)"""))
            db.add(DatasetColumn(dataset_id="dataset-a", version_pk="local-version",
                                 column_name="sales", detected_type="integer"))
            db.execute(text("""
                INSERT INTO principals(principal_id) VALUES ('viewer');
                INSERT INTO organization_members(organization_id,workspace_id,principal_id,employee_id)
                VALUES ('org-a','workspace-a','viewer','EMP-V');
                INSERT INTO member_roles(organization_id,principal_id,role_id)
                VALUES ('org-a','viewer','external_viewer');
                INSERT INTO organizational_assignments(assignment_id,organization_id,principal_id,
                  location_id,role_id,status) VALUES ('av','org-a','viewer','branch-a','external_viewer','active');
            """))
            db.execute(text("INSERT INTO identity_bindings(provider,provider_subject,principal_id) "
                            "VALUES ('supabase',:subject,'viewer')"), {"subject": viewer["user"]["id"]})

        app = FastAPI()
        app.include_router(router)
        metadata = FastAPI()
        metadata.add_middleware(FirebaseAuthorizationMiddleware)
        metadata.include_router(schema_intelligence_router)
        with TestClient(metadata) as client:
            for name in ("roles", "candidates", "relationships", "duplicate-columns"):
                path = "/v2/schema-intelligence/dataset-a/" + name
                print("CHECK metadata", name)
                before = state()
                assert client.get(path).status_code == 401
                assert client.get(path, headers={**headers(member),
                    "X-InsightFlow-Workspace-ID": "workspace-z"}).status_code == 403
                assert state() == before
                result = client.get(path, headers=headers(member))
                assert result.status_code == 200
                if name == "roles":
                    assert [item["column_name"] for item in result.json()] == ["sales"]
                else:
                    assert result.json() == []

        with TestClient(app) as client:
            path = "/v1/managed-datasets/dataset-a"

            def check_read(actor, expected):
                for suffix in ("", "/download"):
                    before = state()
                    result = client.get(path + suffix, headers=headers(actor))
                    print("CHECK dataset read", suffix, result.status_code, expected)
                    assert result.status_code == expected
                    if expected != 200:
                        assert state() == before
                        assert "sales" not in result.text
                    elif suffix:
                        assert result.content.decode("utf-8-sig").splitlines() == ["sales", "42"]
                    else:
                        assert result.json()["dataset_id"] == "dataset-a"

            check_read(member, 200)
            check_read(viewer, 403)
            with sessions.begin() as db:
                db.execute(text("""INSERT INTO resource_grants(organization_id,resource_id,principal_id,
                    permissions,expires_at) VALUES ('org-a','dataset-a','viewer','["dataset.view_original"]',
                    now()+interval '1 hour')"""))
            check_read(viewer, 200)
            def persisted():
                with postgres_engine.connect() as db:
                    return (state(), db.execute(text("SELECT * FROM managed_data.local_dataset")).all(),
                            db.execute(text("SELECT * FROM dataset_versions")).all(),
                            db.execute(text("SELECT * FROM datasets")).all(),
                            db.execute(text("SELECT * FROM dataset_change_proposals")).all(),
                            db.execute(text("SELECT * FROM dataset_copy_mandates")).all())

            before = persisted()
            root = "/v1/managed-datasets"
            for target in (root, path + "/versions"):
                for actor, expected in ((None, 401), (viewer, 403)):
                    result = client.post(target, headers=headers(actor) if actor else {},
                        files={"file": ("local.csv", b"sales\n57\n", "text/csv")})
                    print("CHECK denied upload", target, result.status_code)
                    assert result.status_code == expected
                    assert persisted() == before

            for actor, expected in ((None, 401), (viewer, 403), (member, 200)):
                result = client.post(root + "/duplicate-check", headers=headers(actor) if actor else {},
                    json={"file_sha256": "a"*64, "dataset_name": "Local", "dataset_id": "dataset-a"})
                print("CHECK duplicate", result.status_code)
                assert result.status_code == expected
                if expected == 200:
                    assert result.json()["conflicts"]
                assert persisted() == before

            def catalogue(actor, expected_ids):
                before_list = persisted()
                response = client.get(root, headers=headers(actor))
                print("CHECK catalogue", response.status_code)
                assert response.status_code == 200
                assert [item["dataset_id"] for item in response.json()["datasets"]] == expected_ids
                assert persisted() == before_list

            def check_protected(method, endpoint, **kwargs):
                for actor, expected in ((None, 401), (viewer, 403)):
                    snapshot = persisted()
                    result = client.request(method, endpoint, headers=headers(actor) if actor else {}, **kwargs)
                    print("CHECK proposal or copy", endpoint, result.status_code)
                    assert result.status_code == expected
                    assert persisted() == snapshot

            check_protected("GET", root + "/proposals")
            for endpoint in (root + "/proposals?location_id=branch-a", path + "/proposals"):
                check_protected("POST", endpoint, files={"file": ("local.csv", b"sales\n57\n", "text/csv")})
            for decision in (False, True):
                check_protected("POST", root + "/proposals/fixture/decision", json={"approve": decision})
            check_protected("POST", path + "/copy-controls", json={"kind": "list"})
            result = client.get(root + "/proposals", headers=headers(member))
            print("CHECK branch proposal list", result.status_code)
            assert result.status_code == 200 and result.json()["proposals"] == []
            result = client.post(path + "/copy-controls", json={"kind": "list"}, headers=headers(member))
            print("CHECK branch copy list", result.status_code)
            assert result.status_code == 200 and isinstance(result.json()["choices"], list)
            assert persisted() == before
            catalogue(viewer, ["dataset-a"])
            assert client.delete(path, headers=headers(viewer)).status_code == 403
            assert persisted() == before
            assert client.post(path + "/working-copies", headers=headers(viewer)).status_code == 403
            assert persisted() == before
            with sessions.begin() as db:
                db.execute(text("UPDATE resource_grants SET expires_at=now()-interval '1 minute' "
                                "WHERE principal_id='viewer'"))
            check_read(viewer, 403)
            with sessions.begin() as db:
                db.execute(text("DELETE FROM resource_grants WHERE principal_id='viewer'"))
            check_read(viewer, 403)
            catalogue(viewer, [])
            check_read(member, 200)

        return viewer

    def conversation_workflows():
        from common.conversation_state import STORE
        from firebase_authz.middleware import FirebaseAuthorizationMiddleware
        from secure_excel.routes import router
        import main

        application = FastAPI()
        application.add_middleware(FirebaseAuthorizationMiddleware)
        application.include_router(router)
        application.get("/powerbi/transform/list")(main.powerbi_transform_list)
        application.get("/transform/list")(main.list_transformations)
        session_id = "local-session"
        base = "/v1/conversation/"
        auth = {**headers(member), "X-InsightFlow-Resource-ID": "dataset-a"}
        foreign = {**auth, "X-InsightFlow-Workspace-ID": "workspace-z"}
        with TestClient(application) as client:
            def run(method, path, payload=None):
                before = STORE.snapshot(session_id).to_dict()
                for actor, status in (({}, 401), (foreign, 403)):
                    response = client.request(method, path, headers=actor, json=payload)
                    assert response.status_code == status
                    assert STORE.snapshot(session_id).to_dict() == before
                result = client.request(method, path, headers=auth, json=payload)
                print("CHECK conversation", method, path, result.status_code)
                assert result.status_code == 200
                return result.json()

            for path in ("/excel/ping", "/excel/powerbi/ping"):
                assert run("GET", path)["status"] == "ok"
            assert run("GET", "/transform/list")["transformations"]
            for path in ("/powerbi/transform/list",
                         "/excel/transform/list", "/excel/powerbi/transform/list"):
                assert "filter" in run("GET", path)["supported_operations"]
            updated = run("POST", base + "state/update", {
                "session_id": session_id, "update": {"current_metric": "sales", "query": "total sales"}})
            assert updated["state"]["current_metric"] == "sales"
            assert run("GET", base + "state/" + session_id)["state"]["recent_queries"] == ["total sales"]
            assert "sales" in run("GET", base + "summary/" + session_id)["summary"]
            assert run("POST", base + "suggestions", {"session_id": session_id})["success"]
            tx = base + "transaction/" + session_id
            snapshot = run("POST", tx + "/snapshot")["snapshot"]
            assert snapshot["current_metric"] == "sales"
            cleared = run("POST", base + "reset/" + session_id)["state"]
            assert not cleared["current_metric"]
            restored = run("POST", tx + "/restore", {"snapshot": snapshot})
            assert restored["state"] == snapshot
            assert STORE.snapshot(session_id).to_dict() == snapshot

    def manager_upload_lifecycle():
        from dataset_storage import manager_grants, routes as dataset_routes

        monkeypatch.setattr(manager_grants, "SessionLocal", sessions)
        application = FastAPI()
        application.include_router(dataset_routes.router)
        root = "/v1/managed-datasets"
        body = {"manager_principal_id": "person-b", "location_id": "branch-a"}

        def snapshot():
            with postgres_engine.connect() as db:
                return (
                    list(db.execute(text("SELECT * FROM manager_dataset_upload_grants ORDER BY grant_id"))),
                    list(db.execute(text("SELECT * FROM dataset_change_proposals ORDER BY proposal_id"))),
                    db.scalar(text("SELECT count(*) FROM audit_events")),
                )

        with postgres_engine.begin() as db:
            db.execute(text("""UPDATE organizational_assignments SET role_id='manager'
                               WHERE assignment_id='assignment-b';
                               UPDATE member_roles SET role_id='manager' WHERE principal_id='person-b'"""))

        with TestClient(application) as client:
            def request(method, path, actor, expected, **kwargs):
                response = client.request(method, root + path, headers=headers(actor) if actor else {}, **kwargs)
                print("CHECK upload", method, path.split("?")[0].split("mug_")[0], response.status_code)
                assert response.status_code == expected
                return response.json()

            def current(allowed):
                personal = request("GET", "/upload-grants/me", member, 200)["grants"]
                locations = request("GET", "/upload-scope", member, 200)["locations"]
                assert [item["grant_id"] for item in personal] == allowed
                assert [item["location_id"] for item in locations] == (["branch-a"] if allowed else [])

            before = snapshot()
            for path in ("/upload-scope", "/upload-grants/me", "/upload-grants?location_id=branch-a"):
                request("GET", path, None, 401)
            current([])
            request("GET", "/upload-grants?location_id=branch-a", member, 403)
            request("GET", "/upload-grants/me", owner, 403)
            request("POST", "/upload-grants", None, 401, json=body)
            request("POST", "/upload-grants", member, 403, json=body)
            assert snapshot() == before
            grant = request("POST", "/upload-grants", owner, 200, json=body)["grant"]
            assert grant["status"] == "active"
            identifier = grant["grant_id"]
            active = snapshot()
            assert active[2] == before[2] + 1
            current([identifier])
            listed = request("GET", "/upload-grants?location_id=branch-a", owner, 200)["grants"]
            assert [item["grant_id"] for item in listed] == [identifier]
            path = "/upload-grants/" + identifier
            request("DELETE", path, None, 401)
            request("DELETE", path, member, 403)
            assert snapshot() == active
            revoked = request("DELETE", path, owner, 200)["grant"]
            assert revoked["status"] == "revoked"
            current([])
            assert snapshot()[2] == active[2] + 1
            with postgres_engine.begin() as db:
                assert db.scalar(text("SELECT revoked_at IS NOT NULL FROM manager_dataset_upload_grants "
                                      "WHERE grant_id=:grant"), {"grant": identifier})
                db.execute(text("""UPDATE organizational_assignments SET role_id='branch_head'
                                   WHERE assignment_id='assignment-b';
                                   UPDATE member_roles SET role_id='branch_head' WHERE principal_id='person-b'"""))
            check(owner, 200)

    def transition_checks():
        import tempfile
        from main import download_powerbi_report
        from firebase_authz.middleware import FirebaseAuthorizationMiddleware

        reports = FastAPI()
        reports.add_middleware(FirebaseAuthorizationMiddleware)
        reports.get("/powerbi/reports/{filename}")(download_powerbi_report)
        monkeypatch.setattr(tempfile, "tempdir", str(tmp_path))
        filename = "insightflow-test-" + "a" * 32 + ".pdf"
        file = tmp_path / "insightflow_reports" / filename
        file.parent.mkdir()
        file.write_bytes(b"%PDF-1.4 fixture")
        auth = {**headers(member), "X-InsightFlow-Resource-ID": "dataset-a"}

        def change(sql):
            with postgres_engine.begin() as db:
                db.execute(text(sql))

        with TestClient(reports) as client:
            def report(expected):
                before = state()
                result = client.get("/powerbi/reports/" + filename, headers=auth)
                print("CHECK report", result.status_code, expected)
                assert result.status_code == expected
                if expected == 200:
                    assert result.content == file.read_bytes()
                else:
                    assert result.json()["detail"] == "Permission denied."
                assert state() == before
                assert file.read_bytes() == b"%PDF-1.4 fixture"

            report(200)
            change("UPDATE resource_grants SET expires_at=now()-interval '1 minute'")
            report(403)
            change("UPDATE resource_grants SET expires_at=NULL")
            report(200)
            change("DELETE FROM resource_grants WHERE principal_id='person-b'")
            report(403)
            change("""INSERT INTO resource_grants(organization_id,resource_id,principal_id,permissions)
                      VALUES ('org-a','dataset-a','person-b',
                        '["data.view","worksheet.modify","worksheet.create","operation.undo.own","history.view"]')""")
            report(200)

        from core import db as core_db
        from dataset_storage import routes as dataset_routes, service as storage_service
        from unittest.mock import Mock

        monkeypatch.setattr(core_db, "SessionLocal", sessions)
        storage = Mock(side_effect=AssertionError("Denied operation reached storage"))
        monkeypatch.setattr(storage_service, "SupabaseDatasetStorageProvider", storage)
        protected = FastAPI()
        protected.include_router(dataset_routes.router)

        def denied_actions():
            before = state()
            for path, body in (
                ("management/sections", {"name": "Denied", "location_id": "branch-a"}),
                ("invitations/revoke", {"workspace_id": "org-a", "invitation_id": "pending"}),
            ):
                result = api.post("/v1/authz/" + path, headers=headers(member), json=body)
                print("CHECK scope", path, result.status_code)
                assert result.status_code == 403
                assert state() == before

            with TestClient(protected) as client:
                for method, suffix in (
                    ("GET", ""), ("GET", "/rows"), ("GET", "/profile"),
                    ("GET", "/download"), ("POST", "/working-copies"), ("DELETE", ""),
                ):
                    path = "/v1/managed-datasets/dataset-a" + suffix
                    assert client.request(method, path).status_code == 401
                    result = client.request(method, path, headers=headers(member))
                    print("CHECK dataset", method, suffix, result.status_code)
                    assert result.status_code == 403
                    assert state() == before
                    storage.assert_not_called()

        change("""INSERT INTO locations(location_id,organization_id,name,branch_identifier)
                  VALUES ('branch-b','org-a','Second','BRANCH-B');
                  UPDATE organizational_assignments SET location_id='branch-b'
                  WHERE assignment_id='assignment-b'""")
        directory = "/v1/authz/management/locations"
        result = api.get(directory, headers=headers(member))
        assert result.status_code == 200
        assert [r["location_id"] for r in result.json()["locations"]] == ["branch-b"]
        denied_actions()
        denied_section(member)
        # Migration 0031 retired employee. Use a current non-management role.
        change("""UPDATE organizational_assignments SET location_id='branch-a',role_id='data_analyst'
                  WHERE assignment_id='assignment-b';
                  UPDATE member_roles SET role_id='data_analyst' WHERE principal_id='person-b'""")
        denied_actions()
        denied_section(member)
        denied_section(member, 422, role_id="organization_owner", permissions=["users.manage"])
        change("""UPDATE organizational_assignments SET role_id='branch_head'
                  WHERE assignment_id='assignment-b';
                  UPDATE member_roles SET role_id='branch_head' WHERE principal_id='person-b'""")
        check(owner, 200)
        print("CHECK reassignment and downgrade")

    def check(session, expected):
        response = api.get("/v1/authz/management", headers=headers(session))
        print("CHECK management", response.status_code)
        assert response.status_code == expected
        if expected == 200:
            assert "delegations" in response.json()

    def membership(actor, subject, status):
        response = api.post("/v1/authz/membership/status", headers=headers(actor),
                            json={"workspace_id": "workspace-a",
                                  "target_uid": subject["user"]["id"], "status": status})
        assert response.status_code == 200 and response.json()["success"]
        print("CHECK membership", status, response.status_code)

    def exercise(actor, expected, *, label, invite):
        check(actor, expected)
        before = state()
        section = api.post("/v1/authz/management/sections", headers=headers(actor),
                           json={"name": label, "location_id": "branch-a"})
        assert section.status_code == expected
        result = api.post("/v1/authz/invitations/revoke", headers=headers(actor),
                          json={"workspace_id": "org-a", "invitation_id": invite})
        assert result.status_code == expected
        after = state()
        if expected == 200:
            assert section.json()["name"] == label
            assert result.json()["status"] == "revoked"
            assert after[0] == sorted(before[0] + [label])
            assert after[1][invite] == "revoked" and before[1][invite] == "invited"
            assert after[2] == before[2] + 2
            assert after[3:] == before[3:]
        else:
            assert after == before
        print("CHECK section and invitation", section.status_code, result.status_code)

    def state():
        with postgres_engine.connect() as db:
            return (
                sorted(db.scalars(text("SELECT name FROM sections"))),
                dict(db.execute(text("SELECT invitation_id, status FROM invitations")).all()),
                db.scalar(text("SELECT count(*) FROM audit_events")),
                list(db.execute(text("SELECT * FROM dataset_authorization ORDER BY dataset_id"))),
                list(db.execute(text("SELECT * FROM working_copy_authorization ORDER BY working_copy_id"))),
                list(db.execute(text("SELECT * FROM resource_grants ORDER BY resource_id"))),
                list(db.execute(text("SELECT * FROM organizational_assignments ORDER BY assignment_id"))),
            )

    with httpx.Client(trust_env=False) as gateway, ThreadingHTTPServer(
        ("127.0.0.1", 0), Gateway
    ) as server:
        monkeypatch.setenv("SUPABASE_URL", f"http://127.0.0.1:{server.server_port}")
        threading.Thread(target=server.serve_forever, daemon=True).start()
        try:
            check(owner, 200)
            check(member, 200)
            member = refresh(member)
            check(member, 200)
            monkeypatch.setenv("INSIGHTFLOW_AUTH_REQUIRED", "true")
            pending_mailbox()
            self_reads(member, "active")
            analytics_workflows()
            viewer = dataset_workflows()
            conversation_workflows()
            manager_upload_lifecycle()
            from tools.local_publication_case import verify_publication
            verify_publication(postgres_engine, monkeypatch, tmp_path, signup, headers, member, owner, viewer)
            denied_section(None, 401)
            denied_section(viewer)
            denied_section(member, workspace="workspace-z")
            denied_section(member, 422, organization_id="org-z")
            transition_checks()
            dispatch_matrix(member, 204)
            dispatch_matrix(member, 403, "workspace-z")
            exercise(member, 200, label="Active", invite="first")
            for status in ("suspended", "removed"):
                membership(owner, member, status)
                self_reads(member, status)
                exercise(member, 403, label="Denied", invite="pending")
                member = refresh(member)
                exercise(member, 403, label="Denied", invite="pending")
                dispatch_matrix(member, 403)
                check(owner, 200)
            renewed = member
            # Separate provider logout control. A membership change alone
            # should not be mistaken for global identity revocation.
            with httpx.Client(trust_env=False) as auth:
                logout = auth.post(origin + "/logout", headers={
                    "Authorization": "Bearer " + renewed["access_token"]})
                print("CHECK provider logout", logout.status_code)
                assert logout.is_success
                after = auth.post(origin + "/token?grant_type=refresh_token",
                                  json={"refresh_token": renewed["refresh_token"]})
                print("CHECK refresh after logout", after.status_code)
                assert after.status_code in (400, 401, 403)
                assert "access_token" not in after.json()
            check(owner, 200)
            check(refresh(owner), 200)
        finally:
            server.shutdown()
