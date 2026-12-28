"""Registration and dispatch contracts, separate from domain authorization evidence."""
import asyncio
from collections import Counter
from pathlib import Path

import pytest
from fastapi.routing import APIRoute
from starlette.requests import Request
from starlette.responses import Response

from firebase_authz.middleware import (
    FirebaseAuthorizationMiddleware,
    MANAGED_DATASET_SERVICE_AUTH_POLICY,
    managed_dataset_route_policy,
    PUBLIC_PATHS,
    route_policy,
)

INVENTORY = Path(__file__).resolve().parents[1] / "docs" / "HTTP_AUTHORIZATION_INVENTORY.md"


def _rows():
    module = None
    for line in INVENTORY.read_text(encoding="utf-8").splitlines():
        if line.startswith("## "):
            module = line[3:]
        if not line.startswith("| ") or line.startswith("| Method "):
            continue
        fields = [v.strip() for v in line.strip("|").split("|")]
        assert len(fields) == 11 and all(fields), line
        method, path, *_, gate = fields
        yield method, path.strip("`"), module, gate


def _registered(router):
    for route in router.routes:
        if isinstance(route, APIRoute):
            for method in route.methods:
                yield method, route.path, route.endpoint.__module__
        elif hasattr(route, "original_router"):
            # Newer FastAPI versions keep nested routers instead of flattening.
            yield from _registered(route.original_router)


def test_all_registered_routes_have_a_review_record():
    from main import app

    expected = Counter((m, p, mod) for m, p, mod, _ in _rows())
    assert all(n == 1 for n in Counter((m, p) for m, p, _, _ in _rows()).values())
    assert Counter(_registered(app)) == expected


@pytest.mark.parametrize("method,path,module,gate", list(_rows()),
                         ids=[f"{m} {p}" for m, p, _, _ in _rows()])
def test_dispatch_contract(method, path, module, gate, monkeypatch):
    """Assert the production middleware decision without invoking a live handler."""
    monkeypatch.setenv("INSIGHTFLOW_AUTH_REQUIRED", "true")
    monkeypatch.setenv("AUTHN_PROVIDER_MODE", "supabase")
    monkeypatch.setenv("AUTHZ_PERSISTENCE_PROVIDER", "supabase")
    managed = managed_dataset_route_policy(method, path)
    if managed == MANAGED_DATASET_SERVICE_AUTH_POLICY:
        expected = "handler"
    elif path.startswith("/v2/schema-intelligence/"):
        expected = "analysis.run + workspace"
    elif method == "GET" and path == "/v1/managed-datasets":
        expected = "handler"
    else:
        policy = managed or route_policy(path)
        if policy:
            expected = policy[0] + (" + resource" if policy[1] else " + workspace")
        else:
            expected = "public" if path in PUBLIC_PATHS else "handler"
    assert gate == expected
    reached = []

    async def downstream(request):
        reached.append(request.method)
        return Response(status_code=204)

    request = Request({"type": "http", "method": method, "path": path,
                       "headers": [], "query_string": b""})
    middleware = FirebaseAuthorizationMiddleware(downstream)
    response = asyncio.run(middleware.dispatch(request, downstream))
    if gate in {"handler", "public"}:
        assert reached == [method] and response.status_code == 204
    else:
        assert not reached
        assert response.status_code == 401
        assert b"Supabase authentication required" in response.body


@pytest.mark.parametrize("path", ["/", "/ping", "/powerbi/ping", "/health", "/v1/build-info"])
def test_public_contract(path, monkeypatch):
    """Only these five status and release metadata contracts are intentionally public."""
    import main
    from fastapi.testclient import TestClient

    monkeypatch.setenv("INSIGHTFLOW_AUTH_REQUIRED", "true")
    monkeypatch.setenv("BUILD_GIT_SHA", "local-build")
    client = TestClient(main.app)
    expected = {
        "/": {"status": "ONLINE", "engine": "NEURAL DATA ANALYSIS CORE"},
        "/ping": {"status": "awake"},
        "/powerbi/ping": {"status": "ok", "powerbi": "unmodified"},
        "/health": {"status": "ok", "service": "data-analysis-api", "database_ready": True},
    }
    assert {p for _, p, _, gate in _rows() if gate == "public"} == set(expected) | {"/v1/build-info"}
    if path == "/health":
        monkeypatch.setattr(main, "_PRODUCTION_READY", False)
        unavailable = client.get(path)
        assert unavailable.status_code == 503
        assert unavailable.json() == {"detail": "Required database initialization is not ready."}
        monkeypatch.setattr(main, "_PRODUCTION_READY", True)
    response = client.get(path)
    assert response.status_code == 200
    assert "set-cookie" not in response.headers
    if path == "/v1/build-info":
        data = response.json()
        assert set(data) == {"backend_commit", "backend_git_sha", "frontend_build_id", "build_timestamp"}
        assert data["backend_commit"] == data["backend_git_sha"] == "local-build"
        assert isinstance(data["frontend_build_id"], str)
    else:
        assert response.json() == expected[path]
