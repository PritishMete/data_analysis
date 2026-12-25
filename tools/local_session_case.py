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
        # Migration 0031 retired employee. Use a current non-management role.
        change("""UPDATE organizational_assignments SET location_id='branch-a',role_id='data_analyst'
                  WHERE assignment_id='assignment-b';
                  UPDATE member_roles SET role_id='data_analyst' WHERE principal_id='person-b'""")
        denied_actions()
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
            transition_checks()
            dispatch_matrix(member, 204)
            dispatch_matrix(member, 403, "workspace-z")
            exercise(member, 200, label="Active", invite="first")
            for status in ("suspended", "removed"):
                membership(owner, member, status)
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
