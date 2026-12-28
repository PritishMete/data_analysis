"""Phase 40: three independently invoked remaining management routes."""
pytest_plugins = ["tests.test_phase38_endpoint_runtime"]

import pytest
from sqlalchemy import text


def test_phase40_management_audit_endpoint_scope(management_client):
    client, headers, engine = management_client
    assert client.get("/v1/authz/management/audit").status_code == 401
    before = engine.connect()
    try:
        count_before = before.execute(text("SELECT count(*) FROM audit_events")).scalar_one()
    finally:
        before.close()
    assert client.get("/v1/authz/management/audit", headers=headers).status_code == 403
    foreign = {**headers, "X-InsightFlow-Workspace-ID": "workspace-foreign"}
    assert client.get("/v1/authz/management/audit", headers=foreign).status_code == 403


def test_phase40_management_overview_endpoint_scope(management_client):
    client, headers, engine = management_client
    assert client.get("/v1/authz/management/overview").status_code == 401
    allowed = client.get("/v1/authz/management/overview", headers=headers)
    assert allowed.status_code == 200
    assert "summary" in allowed.json()
    foreign = {**headers, "X-InsightFlow-Workspace-ID": "workspace-foreign"}
    assert client.get("/v1/authz/management/overview", headers=foreign).status_code == 403


def test_phase40_location_update_denial_preserves_state(management_client):
    client, headers, engine = management_client
    with engine.connect() as db:
        before = db.execute(text("SELECT name FROM locations WHERE location_id='branch-a'")).scalar_one()
    assert client.patch("/v1/authz/management/locations/branch-a", json={"name": "forged"}).status_code == 401
    assert client.patch("/v1/authz/management/locations/branch-a", json={"name": "forged"}, headers=headers).status_code == 403
    with engine.connect() as db:
        after = db.execute(text("SELECT name FROM locations WHERE location_id='branch-a'")).scalar_one()
    assert after == before
