"""Local signed sessions against the migrated authorization database."""
import time
from concurrent.futures import ThreadPoolExecutor
from threading import Barrier
from types import SimpleNamespace
from uuid import uuid4

import jwt
import pytest
from cryptography.hazmat.primitives.asymmetric import ec
from fastapi.testclient import TestClient
from sqlalchemy import text
from sqlalchemy.orm import sessionmaker

from tests.test_authz_assignment_index_postgres import _seed_manager_assignments, postgres_engine
from tools import run_authz_migrations as runner


@pytest.fixture
def scope(postgres_engine, monkeypatch):
    monkeypatch.setenv("DATABASE_URL", postgres_engine.url.render_as_string(hide_password=False))
    from firebase_authz import admin_diagnostics, management_domain, supabase_auth, supabase_provider
    from main import app, _rate_limiter
    from dataset_storage import proposals

    engine = postgres_engine
    with engine.connect() as db:
        assert db.dialect.server_version_info[0] == 16
    runner.apply_pending(engine)
    monkeypatch.setattr(_rate_limiter, "engine", engine)
    monkeypatch.setattr(_rate_limiter, "_initialized", False)
    _rate_limiter.initialize()
    _seed_manager_assignments(engine)
    for module in (admin_diagnostics, management_domain, supabase_provider, proposals):
        monkeypatch.setattr(module, "SessionLocal", sessionmaker(bind=engine))
    issuer = "https://fixture.invalid/auth/v1"
    monkeypatch.setenv("AUTHN_PROVIDER_MODE", "supabase")
    monkeypatch.setenv("AUTHZ_PERSISTENCE_PROVIDER", "supabase")
    monkeypatch.setenv("SUPABASE_URL", "https://fixture.invalid")
    monkeypatch.setenv("SUPABASE_AUTH_ISSUER", issuer)
    monkeypatch.setenv("SUPABASE_AUTH_AUDIENCE", "authenticated")
    key = ec.generate_private_key(ec.SECP256R1())
    jwks = SimpleNamespace(get_signing_key_from_jwt=lambda _: SimpleNamespace(key=key.public_key()))
    monkeypatch.setattr(supabase_auth, "_jwks_client", lambda _: jwks)
    monkeypatch.setattr(supabase_auth, "_fetch_supabase_user", lambda token, subject: {
        "id": subject, "email_confirmed_at": "2026-01-01T00:00:00Z",
    })

    def change(sql):
        with engine.begin() as db:
            db.execute(text(sql))

    def rows(sql):
        with engine.connect() as db:
            return db.execute(text(sql)).all()

    def snapshot():
        return rows(" UNION ALL ".join(
            f"SELECT '{table}',to_jsonb(t)::text FROM {table} t"
            for table in ("organizations", "locations", "organization_members", "member_roles",
                          "invitations", "identity_bindings", "principals",
                          "organizational_assignments", "resource_grants", "diagnostic_events",
                          "diagnostic_support_admins", "audit_events", "dataset_authorization",
                          "datasets", "dataset_versions", "dataset_change_proposals",
                          "manager_dataset_upload_grants", "authorization_resources")
        ) + " ORDER BY 1,2")

    change("""
        INSERT INTO identity_bindings(provider,provider_subject,principal_id)
          VALUES ('supabase','person-a','person-a'),('supabase','person-b','person-b');
        INSERT INTO organizations(organization_id,name,created_by_principal_id)
          VALUES ('org-z','Other','person-b');
        INSERT INTO workspaces(workspace_id,organization_id) VALUES ('workspace-z','org-z');
        INSERT INTO locations(location_id,organization_id,name,branch_identifier)
          VALUES ('branch-b','org-a','B','BRANCH-B'),('branch-z','org-z','Z','BRANCH-Z');
        INSERT INTO organization_members(organization_id,workspace_id,principal_id,employee_id)
          VALUES ('org-z','workspace-z','person-b','EMP-Z');
        INSERT INTO member_roles(organization_id,principal_id,role_id)
          VALUES ('org-a','person-a','manager'),('org-a','person-b','external_viewer');
        UPDATE organizational_assignments SET role_id='external_viewer' WHERE assignment_id='assignment-b';
        INSERT INTO diagnostic_support_admins(principal_id,organization_id,branch_id)
          VALUES ('person-a','org-a','branch-a');
        INSERT INTO diagnostic_sessions(session_id,claimed_at,expires_at)
          VALUES ('local',now(),now()+interval '1 hour'),('other',now(),now()+interval '1 hour');
        INSERT INTO diagnostic_events(event_id,session_id,organization_id,user_principal_id,
          branch_id,correlation_id,category,status) VALUES
          ('ea','local','org-a','person-b','branch-a','ref-a','stage','started'),
          ('eb','local','org-a','person-b','branch-b','ref-b','stage','started'),
          ('ez','other','org-z','person-b','branch-z','ref-z','stage','started');
        INSERT INTO authorization_resources(organization_id,resource_id,resource_type,owner_principal_id)
          VALUES ('org-a','dataset-a','dataset','person-a');
        INSERT INTO dataset_authorization(organization_id,dataset_id,owner_principal_id,location_id)
          VALUES ('org-a','dataset-a','person-a','branch-a');
    """)

    def headers(subject):
        now = int(time.time())
        token = jwt.encode(dict(sub=subject, email=subject+"@example.test",
                                session_id=str(uuid4()), iat=now, exp=now+600,
                                iss=issuer, aud="authenticated", role="authenticated"),
                           key, algorithm="ES256")
        return {"Authorization": "Bearer " + token, "X-InsightFlow-Workspace-ID": "workspace-a"}

    actor = headers("person-a")
    client = TestClient(app, headers=actor)

    def denied(method, path, status, **kwargs):
        before = snapshot()
        response = client.request(method, path, **kwargs)
        assert response.status_code == status
        assert all(ref not in response.text for ref in ("ref-a", "ref-b", "ref-z"))
        assert snapshot() == before

    try:
        yield SimpleNamespace(client=client, change=change, rows=rows, denied=denied,
                              actor=actor, viewer=headers("person-b"), guest=headers("guest"),
                              app=app, engine=engine)
    finally:
        client.close()


EXPORT = "/v1/admin/export"
LOC = "/v1/authz/management/locations/"
STATUS = "/v1/authz/membership/status"
GRANT = "/v1/authz/resource-grants"
SUSPEND = dict(workspace_id="workspace-a", target_uid="person-b", status="suspended")
HEAD = """
    UPDATE organizational_assignments SET role_id='branch_head' WHERE assignment_id='assignment-a';
    UPDATE member_roles SET role_id='branch_head' WHERE principal_id='person-a';
"""


def test_support_export_moves(scope):
    s = scope

    def exported(org, expected):
        response = s.client.get(EXPORT, params={"organization_id": org})
        assert response.status_code == 200
        assert [row["event_id"] for row in response.json()] == [expected]

    exported("org-a", "ea")
    s.denied("GET", EXPORT+"?branch_id=branch-b", 403)
    s.denied("GET", EXPORT+"?organization_id=org-z", 409)
    s.change("UPDATE diagnostic_support_admins SET branch_id='branch-b'")
    s.denied("GET", EXPORT+"?branch_id=branch-a", 403)
    exported("org-a", "eb")
    s.change("""
        INSERT INTO organization_members(organization_id,workspace_id,principal_id,employee_id)
          VALUES ('org-z','workspace-z','person-a','EMP-AZ');
        UPDATE diagnostic_support_admins SET organization_id='org-z',branch_id='branch-z';
    """)
    s.denied("GET", EXPORT+"?organization_id=org-a", 403)
    exported("org-z", "ez")
    s.change("UPDATE organization_members SET status='suspended' WHERE organization_id='org-z' AND principal_id='person-a'")
    s.denied("GET", EXPORT+"?organization_id=org-z", 409)
    s.change("UPDATE organization_members SET status='active'; UPDATE diagnostic_support_admins SET active=false")
    s.denied("GET", EXPORT+"?organization_id=org-z", 403)
    assert s.rows("SELECT organization_id FROM audit_events WHERE action='diagnostic.report.exported' ORDER BY 1") == [
        ("org-a",), ("org-a",), ("org-z",)]


def test_support_management_boundary(scope):
    s = scope
    body = {"name": "Updated"}
    for branch in ("branch-a", "branch-b", "branch-z"):
        s.denied("PATCH", LOC+branch, 403, json=body)
    s.change(HEAD)
    assert s.client.patch(LOC+"branch-a", json=body).status_code == 200
    s.denied("PATCH", LOC+"branch-b", 403, json=body)
    s.denied("PATCH", LOC+"branch-z", 403, json=body)
    assert s.rows("SELECT name FROM locations WHERE location_id='branch-a'") == [("Updated",)]


@pytest.mark.parametrize("transition", ["move", "downgrade", "revoke"])
def test_inflight_location_update(scope, transition):
    from sqlalchemy import event

    s = scope
    s.change(HEAD)
    assert s.client.patch(LOC+"branch-a", json={"name": "Original"}).status_code == 200
    gate = Barrier(2, timeout=15)

    paused = False

    def before_read(conn, cursor, statement, parameters, context, many):
        nonlocal paused
        if "identity_bindings" in statement and "SELECT" in statement and not paused:
            paused = True
            gate.wait()
            gate.wait()

    with ThreadPoolExecutor(1) as pool:
        event.listen(s.engine, "before_cursor_execute", before_read)
        try:
            future = pool.submit(s.client.patch, LOC+"branch-a", json={"name": "Changed"})
            gate.wait()
            s.change({
                "move": "UPDATE organizational_assignments SET location_id='branch-b' WHERE assignment_id='assignment-a'",
                "downgrade": "UPDATE organizational_assignments SET role_id='manager' WHERE assignment_id='assignment-a'; UPDATE member_roles SET role_id='manager' WHERE principal_id='person-a'",
                "revoke": "UPDATE organization_members SET status='revoked' WHERE principal_id='person-a'",
            }[transition])
            gate.wait()
            response = future.result()
        finally:
            event.remove(s.engine, "before_cursor_execute", before_read)
        assert response.status_code == 403
    assert s.rows("SELECT name FROM locations WHERE location_id='branch-a'") == [("Original",)]
    if transition == "move":
        assert s.client.patch(LOC+"branch-b", json={"name": "New"}).status_code == 200
        assert s.rows("SELECT name FROM locations WHERE location_id='branch-b'") == [("New",)]


def test_membership_duplicate(scope):
    s = scope
    s.denied("POST", STATUS, 403, json=SUSPEND)
    s.change(HEAD)
    s.denied("POST", STATUS, 403, json=dict(SUSPEND, workspace_id="workspace-z"))
    gate = Barrier(2, timeout=15)

    def suspend(_):
        client = TestClient(s.app, headers=s.actor)
        try:
            gate.wait()
            return client.post(STATUS, json=SUSPEND).status_code
        finally:
            client.close()

    with ThreadPoolExecutor(2) as pool:
        assert list(pool.map(suspend, range(2))) == [200, 200]
    assert s.rows("SELECT status FROM organization_members WHERE principal_id='person-b' ORDER BY organization_id") == [
        ("suspended",), ("active",)]


def test_viewer_grant(scope):
    s = scope
    body = dict(workspace_id="workspace-a", resource_id="dataset-a", target_uid="person-b",
                permissions=["dataset.view_original"], expires_at=int(time.time()*1000)+60000)
    s.denied("POST", GRANT, 403, json=body)
    s.change(HEAD)
    s.denied("POST", GRANT, 403, json=body, headers=s.viewer)
    s.denied("POST", GRANT, 403, json=dict(body, workspace_id="workspace-z"))
    check = "/v1/authz/check"
    query = dict(workspace_id="workspace-a", resource_id="dataset-a", action="dataset.view_original")
    s.denied("POST", check, 403, json=query, headers=s.viewer)
    assert s.client.post(GRANT, json=body).status_code == 200
    assert s.client.post(check, headers=s.viewer, json=query).json()["authorized"]
    # Hold a granted row uncommitted until a concurrent withdrawal reaches its upsert.
    from sqlalchemy import event
    from threading import Event

    written, revoking = Event(), Event()

    def synchronize(conn, cursor, statement, parameters, context, many):
        if "INSERT INTO resource_grants" in statement:
            revoking.set()

    def hold_grant(conn, cursor, statement, parameters, context, many):
        if "INSERT INTO resource_grants" in statement and not written.is_set():
            written.set()
            assert revoking.wait(15)

    event.listen(s.engine, "after_cursor_execute", hold_grant)
    with ThreadPoolExecutor(1) as pool:
        try:
            grant = pool.submit(s.client.post, GRANT, json=body)
            assert written.wait(15)
            event.listen(s.engine, "before_cursor_execute", synchronize)
            response = s.client.post(GRANT, json=dict(body, permissions=[], expires_at=None))
            assert response.status_code == grant.result().status_code == 200
        finally:
            revoking.set()
            if event.contains(s.engine, "before_cursor_execute", synchronize):
                event.remove(s.engine, "before_cursor_execute", synchronize)
            event.remove(s.engine, "after_cursor_execute", hold_grant)
    assert s.rows("SELECT permissions, expires_at FROM resource_grants") == [([], None)]
    s.denied("POST", check, 403, json=query, headers=s.viewer)


@pytest.mark.parametrize("page", ["people", "overview", "assignments", "audit"])
def test_directory_reassignment(scope, page):
    s = scope
    s.change(HEAD)
    url = "/v1/authz/management/" + page
    s.change("""
        INSERT INTO audit_events(event_id,organization_id,actor_principal_id,action,outcome,metadata)
        VALUES ('aa','org-a','person-a','fixture','success','{"location_id":"branch-a"}'),
               ('ab','org-a','person-b','fixture','success','{"location_id":"branch-b"}')
    """)
    s.denied("GET", url, 403, headers={"X-InsightFlow-Workspace-ID": "workspace-z"})
    for branch in ("branch-a", "branch-b"):
        if branch == "branch-b":
            s.change("UPDATE organizational_assignments SET location_id='branch-b' WHERE assignment_id='assignment-a'")
        response = s.client.get(url)
        assert response.status_code == 200
        data = response.json()
        if page == "overview":
            assert {r["location_id"] for r in data["locations"]} == {branch}
        elif page == "audit":
            assert [row["event_id"] for row in data["audit"]] == ["a" + branch[-1]]
        else:
            key = "employee_id" if page == "people" else "assignment_id"
            target = "EMP-B" if page == "people" else "assignment-b"
            assert (target in {r[key] for r in data[page]}) == (branch == "branch-a")
    s.change("UPDATE organization_members SET status='removed' WHERE principal_id='person-a'")
    s.denied("GET", url, 403)


@pytest.mark.parametrize("withdraw", [False, True])
def test_publication(scope, withdraw):
    from sqlalchemy import event

    s = scope
    s.change(HEAD)
    s.change("""
        UPDATE member_roles SET role_id='manager' WHERE principal_id='person-b';
        UPDATE organizational_assignments SET role_id='manager' WHERE assignment_id='assignment-b';
        INSERT INTO manager_dataset_upload_grants(grant_id,organization_id,workspace_id,
          manager_principal_id,location_id,granted_by_principal_id)
          VALUES ('upload','org-a','workspace-a','person-b','branch-a','person-a');
        INSERT INTO datasets(dataset_id,organization_id,dataset_name,status)
          VALUES ('candidate','org-a','Report','processing');
        INSERT INTO dataset_versions(version_pk,dataset_id,version_id,version_number,file_hash,original_filename,status)
          VALUES ('pk','candidate','v1',1,repeat('a',64),'report.csv','processing');
        INSERT INTO dataset_change_proposals(proposal_id,organization_id,workspace_id,dataset_id,
          location_id,candidate_version_pk,candidate_version_id,submitted_by_principal_id,
          original_filename,file_size,file_hash,dataset_kind,upload_grant_id)
          VALUES ('p','org-a','workspace-a','candidate','branch-a','pk','v1','person-b',
                  'report.csv',10,repeat('a',64),'new','upload')
    """)
    path = "/v1/managed-datasets/proposals/p/decision"
    body = {"approve": True}
    s.denied("POST", path, 403, json=body, headers=s.viewer)
    gate = Barrier(2, timeout=15)

    def before_lock(conn, cursor, statement, parameters, context, many):
        if "FOR SHARE OF g, oa" in statement:
            gate.wait()
            gate.wait()

    if withdraw:
        event.listen(s.engine, "before_cursor_execute", before_lock)
        try:
            with ThreadPoolExecutor(1) as pool:
                pending = pool.submit(s.client.post, path, json=body)
                gate.wait()
                s.change("UPDATE manager_dataset_upload_grants SET revoked_at=now(),revoked_by_principal_id='person-a'")
                gate.wait()
                response = pending.result()
        finally:
            event.remove(s.engine, "before_cursor_execute", before_lock)
    else:
        response = s.client.post(path, json=body)
    assert response.status_code == 200, response.text
    expected = "stale" if withdraw else "approved"
    assert response.json()["status"] == expected
    assert s.rows("SELECT status FROM dataset_change_proposals") == [(expected,)]
    assert s.rows("SELECT current_version_id FROM datasets") == [(None if withdraw else "v1",)]
    assert s.rows("SELECT count(*) FROM dataset_authorization WHERE dataset_id='candidate'") == [(int(not withdraw),)]
    assert s.rows("SELECT status FROM dataset_versions") == [("processing" if withdraw else "ready",)]


OWNER = """
    UPDATE organizational_assignments SET role_id='organization_owner',location_id=NULL
      WHERE assignment_id='assignment-a';
    UPDATE member_roles SET role_id='organization_owner' WHERE principal_id='person-a';
"""


def test_owner_role_change(scope):
    s = scope
    path = "/v1/authz/roles/mutate"
    body = dict(workspace_id="workspace-a", target_uid="person-b", role_id="manager", enabled=True)
    s.denied("POST", path, 403, json=body)
    s.change(HEAD)
    s.denied("POST", path, 403, json=dict(body, role_id="organization_owner"))
    s.change("UPDATE organizational_assignments SET location_id='branch-b' WHERE assignment_id='assignment-b'")
    s.denied("POST", path, 403, json=body)
    s.change(OWNER)
    s.denied("POST", path, 403, json=dict(body, workspace_id="workspace-z"))
    for enabled in (True, False):
        response = s.client.post(path, json=dict(body, enabled=enabled))
        assert response.status_code == 200, response.text
        assert s.rows("""SELECT count(*) FROM member_roles WHERE principal_id='person-b'
                         AND role_id='manager' AND organization_id='org-a'""") == [(int(enabled),)]
    s.change("UPDATE organization_members SET status='suspended' WHERE principal_id='person-a'")
    s.denied("POST", path, 403, json=body)


def test_conflicting_assignments(scope):
    s = scope
    path = "/v1/authz/management/assignments/manager"
    body = dict(principal_id="person-b", location_id="branch-a")
    s.denied("POST", path, 403, json=body)
    s.change(OWNER)
    s.change("UPDATE organizational_assignments SET status='inactive' WHERE assignment_id='assignment-b'")
    gate = Barrier(2, timeout=15)

    def assign(branch):
        gate.wait()
        return s.client.post(path, json=dict(body, location_id=branch)).status_code

    with ThreadPoolExecutor(2) as pool:
        branches = ["branch-a", "branch-b"]
        results = list(pool.map(assign, branches))
    assert sorted(results) == [200, 409]
    assert s.rows("""SELECT location_id FROM organizational_assignments
                     WHERE principal_id='person-b' AND status='active'""") == [(branches[results.index(200)],)]
    assert s.rows("SELECT count(*) FROM audit_events WHERE action='management.manager.assigned'") == [(1,)]


def test_invitation_redemption(scope):
    s = scope
    s.change("""
        INSERT INTO organizations(organization_id,name,created_by_principal_id)
          VALUES ('org-c','Onboarding','person-a');
        INSERT INTO workspaces(workspace_id,organization_id) VALUES ('org-c','org-c');
        INSERT INTO locations(location_id,organization_id,name,branch_identifier)
          VALUES ('branch-c','org-c','C','BRANCH-C');
        INSERT INTO invitations(invitation_id,organization_id,email,employee_id,role_id,location_id)
          VALUES ('invite','org-c','guest@example.test','EMP-C','data_analyst','branch-c');
    """)
    path = "/v1/authz/invitations/accept"
    body = dict(invitation_id="invite", workspace_id="org-c")
    s.denied("POST", path, 403, json=body)
    s.denied("POST", path, 403, json=dict(body, workspace_id="org-a"), headers=s.guest)
    gate = Barrier(2, timeout=15)

    def redeem(_):
        gate.wait()
        return s.client.post(path, json=body, headers=s.guest).status_code

    with ThreadPoolExecutor(2) as pool:
        assert sorted(pool.map(redeem, range(2))) == [200, 403]
    s.denied("POST", path, 403, json=body, headers=s.guest)
    assert s.rows("""SELECT m.status, a.location_id, r.role_id FROM organization_members m
        JOIN member_roles r USING (organization_id, principal_id)
        JOIN organizational_assignments a USING (organization_id, principal_id, role_id)
        JOIN identity_bindings b USING (principal_id)
        WHERE m.organization_id='org-c' AND b.provider_subject='guest'""") == [
        ("active", "branch-c", "data_analyst")]
