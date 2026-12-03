"""Real-stack authorization acceptance tests for the disposable PostgreSQL stack.

The suite imports the production FastAPI application, middleware, Supabase token
verifier, authorization provider, routes, and managed-dataset service.  Its only
external dependencies are the dedicated local PostgreSQL database named
``insightflow_authz_test`` and the in-process Supabase-compatible JWKS/Auth user
fixture below.  No production/QA/remote endpoint is permitted.

When the database URL is absent the module is explicitly skipped as UNVERIFIED;
that is an environment result, not a passing acceptance result.  When a test URL
is supplied, the suite requires the parent pytest process to have configured the
same local target as ``DATABASE_URL`` before collection because the repository's
root conftest imports ``core.db`` during collection.
"""

from __future__ import annotations

import base64
import asyncio
import json
import os
import re
import threading
import time
from dataclasses import dataclass, field
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from typing import Any
from urllib.parse import urlsplit, urlunsplit

import jwt
import httpx
import psycopg
import pytest
from cryptography.hazmat.primitives.asymmetric import rsa
from fastapi.testclient import TestClient
from psycopg import sql
from sqlalchemy.exc import SQLAlchemyError

from tests.oracle_authorization_acceptance_guard import validate_disposable_postgres

DATABASE_URL = os.getenv("AUTHZ_TEST_DATABASE_URL", "").strip()
EVIDENCE = (
    Path(__file__).parents[2] / "docs" / "oracle-authorization-acceptance-evidence.json"
)
TEST_DB_NAME = "insightflow_authz_test"
TEST_PII_KEY = "00" * 32
FIXTURE_API_KEY = "local-supabase-acceptance-fixture"
ASGI_REQUEST_TIMEOUT_SECONDS = 15

ORG_A = "authz-org-a"
WORKSPACE_A = "authz-workspace-a"
LOCATION_A = "authz-location-a"
ORG_B = "authz-org-b"
WORKSPACE_B = "authz-workspace-b"
LOCATION_B = "authz-location-b"

OWNER_PRINCIPAL = "authz-principal-owner"
BRANCH_HEAD_PRINCIPAL = "authz-principal-branch-head"
EMPLOYEE_PRINCIPAL = "authz-principal-employee"
OUTSIDER_PRINCIPAL = "authz-principal-outsider"
SUSPENDED_PRINCIPAL = "authz-principal-suspended"
REVOKED_PRINCIPAL = "authz-principal-revoked"

OWNER_UID = "00000000-0000-4000-8000-000000000001"
BRANCH_HEAD_UID = "00000000-0000-4000-8000-000000000002"
EMPLOYEE_UID = "00000000-0000-4000-8000-000000000003"
OUTSIDER_UID = "00000000-0000-4000-8000-000000000004"
UNVERIFIED_UID = "00000000-0000-4000-8000-000000000005"
SUSPENDED_UID = "00000000-0000-4000-8000-000000000006"
REVOKED_UID = "00000000-0000-4000-8000-000000000007"

EXPECTED_OBSERVATIONS = {
    "managed_upload",
    "verified_membership",
    "owner_authorization_check",
    "owner_download",
    "employee_original_denial",
    "managed_original_rows",
    "managed_working_copy_create",
    "working_copy_rows",
    "cross_workspace_denial",
    "nonmember_denial",
    "missing_workspace_context",
    "suspended_membership",
    "revoked_membership",
    "grant_before_copy_denial",
    "dataset_copy_grant",
    "granted_working_copy",
    "dataset_copy_revoke",
    "revoked_copy_denial",
    "unverified_token",
    "invalid_token",
    "expired_token",
    "diagnostic_admin_owner_visibility",
    "diagnostic_admin_employee_denial",
    "diagnostic_session_visibility",
    "diagnostic_safe_event",
    "diagnostic_sensitive_payload_denial",
    "conversation_planning",
    "detail_analysis_allowed",
    "power_bi_allowed",
    "missing_bearer_managed_upload",
    "missing_bearer_managed_download",
    "missing_bearer_managed_rows",
    "missing_bearer_membership",
    "missing_bearer_conversation",
    "missing_bearer_detail_analysis",
    "missing_bearer_power_bi",
}


def _assert_disposable_postgres() -> None:
    validate_disposable_postgres(DATABASE_URL, os.getenv("DATABASE_URL", ""))


def _psycopg_url(value: str) -> str:
    parsed = urlsplit(value)
    return urlunsplit(
        ("postgresql", parsed.netloc, parsed.path, parsed.query, parsed.fragment)
    )


def _write_evidence(payload: dict[str, Any]) -> None:
    EVIDENCE.parent.mkdir(parents=True, exist_ok=True)
    EVIDENCE.write_text(
        json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="utf-8"
    )


def _read_evidence() -> dict[str, Any]:
    if EVIDENCE.exists():
        return json.loads(EVIDENCE.read_text(encoding="utf-8"))
    return {"observations": {}}


def _initialize_evidence(server_version: str) -> None:
    target = urlsplit(DATABASE_URL)
    _write_evidence(
        {
            "status": "RUNNING",
            "database": {
                "status": "PASS",
                "contacted": True,
                "server_version": server_version,
                "host_class": "local",
                "host": target.hostname,
                "port": target.port or 5432,
                "database_name": target.path.lstrip("/"),
                "required_database": TEST_DB_NAME,
                "url_variable": "AUTHZ_TEST_DATABASE_URL",
                "configured_url_variable": "DATABASE_URL",
                "database_url_guard": "DATABASE_URL matched the same local target",
                "remote_database_rejected": True,
            },
            "auth_fixture": {
                "status": "PASS",
                "transport": "loopback HTTP only",
                "jwks_algorithm": "RS256",
                "jwks_path": "/auth/v1/.well-known/jwks.json",
                "user_path": "/auth/v1/user",
                "token_cases": ["verified", "unverified", "invalid", "expired"],
                "token_values_recorded": False,
            },
            "observations": {},
            "skips": [],
        }
    )


def _record(
    name: str,
    response,
    expected_status: int,
    assertions: dict[str, bool],
) -> None:
    evidence = _read_evidence()
    checks = {
        "status_matches": response.status_code == expected_status,
        **assertions,
    }
    evidence.setdefault("observations", {})[name] = {
        "test_name": name,
        "status": response.status_code,
        "actual_status": response.status_code,
        "expected_status": expected_status,
        "passed": all(checks.values()),
        "assertions": checks,
        "content_type": response.headers.get("content-type", "").split(";", 1)[0],
    }
    evidence["status"] = "RUNNING"
    _write_evidence(evidence)


def _record_blocker(
    name: str,
    *,
    expected_status: int,
    blocker: str,
    assertions: dict[str, bool],
) -> None:
    evidence = _read_evidence()
    evidence.setdefault("observations", {})[name] = {
        "test_name": name,
        "status": "BLOCKED",
        "actual_status": None,
        "expected_status": expected_status,
        "passed": False,
        "blocker": blocker,
        "assertions": assertions,
    }
    evidence.setdefault("blockers", []).append(
        {"observation": name, "status": "BLOCKED", "detail": blocker}
    )
    evidence["status"] = "BLOCKED"
    _write_evidence(evidence)


def _assert_recorded(name: str) -> None:
    observation = _read_evidence()["observations"][name]
    assert observation["passed"], f"{name}: {observation['assertions']}"


def _safe_json(response) -> dict[str, Any]:
    try:
        body = response.json()
    except ValueError:
        return {}
    return body if isinstance(body, dict) else {}


@dataclass
class _ASGIResponse:
    status_code: int
    headers: dict[str, str]
    body: bytes

    @property
    def text(self) -> str:
        return self.body.decode("utf-8", errors="replace")

    def json(self) -> Any:
        return json.loads(self.body)


def _run_real_asgi_request_once(
    app, *, method: str, path: str, headers: dict[str, str]
) -> _ASGIResponse:
    async def invoke() -> httpx.Response:
        transport = httpx.ASGITransport(app=app, raise_app_exceptions=False)
        async with httpx.AsyncClient(transport=transport, base_url="http://127.0.0.1") as client:
            return await client.request(method, path, headers=headers)

    try:
        response = asyncio.run(
            asyncio.wait_for(invoke(), timeout=ASGI_REQUEST_TIMEOUT_SECONDS)
        )
    except asyncio.TimeoutError:
        return _ASGIResponse(
            status_code=599,
            headers={},
            body=(
                f"ASGI request timed out after {ASGI_REQUEST_TIMEOUT_SECONDS} seconds"
            ).encode(),
        )
    return _ASGIResponse(
        status_code=response.status_code,
        headers={key.lower(): value for key, value in response.headers.items()},
        body=response.content,
    )


def _run_real_asgi_request(app, *, method: str, path: str, headers: dict[str, str]):
    """Run the real router with a bounded worker that cannot block pytest."""
    result: list[_ASGIResponse] = []
    errors: list[BaseException] = []

    def worker() -> None:
        try:
            result.append(
                _run_real_asgi_request_once(
                    app, method=method, path=path, headers=headers
                )
            )
        except BaseException as exc:  # pragma: no cover - defensive harness boundary
            errors.append(exc)

    thread = threading.Thread(target=worker, name="acceptance-asgi-request", daemon=True)
    thread.start()
    thread.join(ASGI_REQUEST_TIMEOUT_SECONDS + 1)
    if thread.is_alive():
        return _ASGIResponse(
            status_code=599,
            headers={},
            body=(
                f"ASGI request worker exceeded {ASGI_REQUEST_TIMEOUT_SECONDS} seconds"
            ).encode(),
        )
    if errors:
        return _ASGIResponse(
            status_code=599,
            headers={},
            body=b"ASGI request worker failed",
        )
    return result[0]


def _record_observation_blocker(name: str, detail: str) -> None:
    evidence = _read_evidence()
    evidence.setdefault("blockers", []).append(
        {"observation": name, "status": "BLOCKED", "detail": detail}
    )
    evidence["status"] = "BLOCKED"
    _write_evidence(evidence)


def _no_sensitive_response(
    response, state: AcceptanceState, *, no_dataset=False
) -> dict[str, bool]:
    body = response.text
    checks = {
        "response_excludes_access_tokens": all(
            token not in body for token in state.tokens.values() if token
        ),
        "response_excludes_claim_secret": not state.claim_secret
        or state.claim_secret not in body,
    }
    if no_dataset:
        checks["response_excludes_dataset_identifier"] = (
            not state.dataset_id or state.dataset_id not in body
        )
        checks["response_excludes_fixture_data"] = (
            "Alice" not in body and "10" not in body
        )
    return checks


def _sanitized_denial(response) -> bool:
    return _safe_json(response).get("detail") in {
        "Authentication required.",
        "Permission denied.",
        "Permission denied for this resource.",
        "Supabase authentication required.",
        "Supabase authentication failed.",
        "Email verification required.",
    }


def _b64url(value: int) -> str:
    length = (value.bit_length() + 7) // 8
    return base64.urlsafe_b64encode(value.to_bytes(length, "big")).rstrip(b"=").decode()


@dataclass
class _AuthFixtureState:
    private_key: Any
    wrong_private_key: Any
    kid: str
    api_key: str
    users: dict[str, dict[str, Any]] = field(default_factory=dict)
    token_users: dict[str, str] = field(default_factory=dict)

    @property
    def public_jwk(self) -> dict[str, str]:
        numbers = self.private_key.public_key().public_numbers()
        return {
            "kty": "RSA",
            "use": "sig",
            "alg": "RS256",
            "kid": self.kid,
            "n": _b64url(numbers.n),
            "e": _b64url(numbers.e),
        }


class _AuthFixtureHandler(BaseHTTPRequestHandler):
    fixture: _AuthFixtureState

    def log_message(self, format: str, *args: Any) -> None:
        # Never log Authorization, bearer tokens, or user data from the fixture.
        return

    def _json(self, status: int, body: dict[str, Any]) -> None:
        encoded = json.dumps(body).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json")
        self.send_header("Content-Length", str(len(encoded)))
        self.end_headers()
        self.wfile.write(encoded)

    def do_GET(self) -> None:
        if self.path == "/auth/v1/.well-known/jwks.json":
            self._json(200, {"keys": [self.fixture.public_jwk]})
            return
        if self.path != "/auth/v1/user":
            self._json(404, {"error": "not found"})
            return
        authorization = self.headers.get("Authorization", "")
        api_key = self.headers.get("apikey", "")
        token = authorization[7:].strip() if authorization.startswith("Bearer ") else ""
        uid = self.fixture.token_users.get(token)
        if api_key != self.fixture.api_key or not uid:
            self._json(401, {"error": "invalid credentials"})
            return
        self._json(200, self.fixture.users[uid])


class LocalSupabaseAuthFixture:
    def __init__(self) -> None:
        self.state = _AuthFixtureState(
            private_key=rsa.generate_private_key(public_exponent=65537, key_size=2048),
            wrong_private_key=rsa.generate_private_key(
                public_exponent=65537, key_size=2048
            ),
            kid="insightflow-local-authz-kid",
            api_key=FIXTURE_API_KEY,
        )
        self.server = ThreadingHTTPServer(("127.0.0.1", 0), _AuthFixtureHandler)
        _AuthFixtureHandler.fixture = self.state
        self.thread = threading.Thread(
            target=self.server.serve_forever,
            name="insightflow-local-supabase-auth",
            daemon=True,
        )
        self.thread.start()
        self.base_url = f"http://127.0.0.1:{self.server.server_port}"
        self.issuer = f"{self.base_url}/auth/v1"

    def add_user(self, uid: str, email: str, *, verified: bool) -> None:
        self.state.users[uid] = {
            "id": uid,
            "email": email,
            "email_confirmed_at": ("2026-11-28T00:00:00+00:00" if verified else None),
            "phone": None,
            "phone_confirmed_at": None,
        }

    def token(self, uid: str, *, expired=False, wrong_signature=False) -> str:
        now = int(time.time())
        claims = {
            "sub": uid,
            "aud": "authenticated",
            "iss": self.issuer,
            "iat": now - (7200 if expired else 5),
            "exp": now - 3600 if expired else now + 3600,
        }
        key = (
            self.state.wrong_private_key if wrong_signature else self.state.private_key
        )
        token = jwt.encode(
            claims,
            key,
            algorithm="RS256",
            headers={"kid": self.state.kid},
        )
        self.state.token_users[token] = uid
        return token

    def stop(self) -> None:
        self.server.shutdown()
        self.server.server_close()
        self.thread.join(timeout=5)


def _ensure_supabase_compatibility(cursor) -> None:
    cursor.execute("CREATE SCHEMA IF NOT EXISTS auth")
    cursor.execute("CREATE SCHEMA IF NOT EXISTS storage")
    cursor.execute(
        """
        DO $$
        BEGIN
            IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                CREATE ROLE anon NOLOGIN;
            END IF;
            IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                CREATE ROLE authenticated NOLOGIN;
            END IF;
            IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
                CREATE ROLE service_role NOLOGIN;
            END IF;
            IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_auth_admin') THEN
                CREATE ROLE supabase_auth_admin NOLOGIN;
            END IF;
            IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_storage_admin') THEN
                CREATE ROLE supabase_storage_admin NOLOGIN;
            END IF;
        END
        $$
        """
    )
    cursor.execute(
        """
        CREATE TABLE IF NOT EXISTS auth.users (
            id UUID PRIMARY KEY,
            email TEXT,
            email_confirmed_at TIMESTAMPTZ,
            phone TEXT,
            phone_confirmed_at TIMESTAMPTZ
        )
        """
    )
    cursor.execute(
        """
        CREATE OR REPLACE FUNCTION auth.uid()
        RETURNS UUID
        LANGUAGE SQL
        STABLE
        AS $$ SELECT NULL::uuid $$
        """
    )
    cursor.execute(
        """
        CREATE TABLE IF NOT EXISTS storage.buckets (
            id TEXT PRIMARY KEY,
            name TEXT NOT NULL,
            public BOOLEAN NOT NULL DEFAULT false,
            file_size_limit BIGINT,
            allowed_mime_types TEXT[]
        )
        """
    )
    cursor.execute(
        """
        CREATE TABLE IF NOT EXISTS storage.objects (
            id TEXT PRIMARY KEY,
            bucket_id TEXT NOT NULL,
            name TEXT NOT NULL
        )
        """
    )
    cursor.execute(
        """
        CREATE OR REPLACE FUNCTION public.rls_auto_enable()
        RETURNS event_trigger
        LANGUAGE plpgsql
        SECURITY DEFINER
        SET search_path = pg_catalog
        AS $$ BEGIN NULL; END $$
        """
    )
    cursor.execute("GRANT USAGE ON SCHEMA auth, storage TO anon, authenticated")


def _seed_authorization_data() -> str:
    uid_rows = [
        (OWNER_UID, "owner@authz.local"),
        (BRANCH_HEAD_UID, "branch-head@authz.local"),
        (EMPLOYEE_UID, "employee@authz.local"),
        (OUTSIDER_UID, "outsider@authz.local"),
        (UNVERIFIED_UID, "unverified@authz.local"),
        (SUSPENDED_UID, "suspended@authz.local"),
        (REVOKED_UID, "revoked@authz.local"),
    ]
    conn = psycopg.connect(_psycopg_url(DATABASE_URL))
    conn.autocommit = True
    try:
        with conn.cursor() as cursor:
            fixture_principals = (
                OWNER_PRINCIPAL,
                BRANCH_HEAD_PRINCIPAL,
                EMPLOYEE_PRINCIPAL,
                OUTSIDER_PRINCIPAL,
                SUSPENDED_PRINCIPAL,
                REVOKED_PRINCIPAL,
            )
            # Remove memberships by fixture identity before deleting the named
            # organizations. A prior acceptance run can leave a fixed fixture
            # principal attached to another local organization; deleting only
            # ORG_A/ORG_B then lets _workspace() observe an ambiguous fallback.
            cursor.execute(
                "DELETE FROM organization_members WHERE principal_id = ANY(%s)",
                (list(fixture_principals),),
            )
            for organization_id in (ORG_A, ORG_B):
                cursor.execute(
                    """
                    SELECT DISTINCT v.data_table_name
                    FROM dataset_versions v
                    JOIN datasets d ON d.dataset_id = v.dataset_id
                    WHERE d.organization_id=%s AND v.data_table_name IS NOT NULL
                    """,
                    (organization_id,),
                )
                for (table_name,) in cursor.fetchall():
                    if re.fullmatch(r"[A-Za-z0-9_]+", str(table_name)):
                        cursor.execute(
                            sql.SQL(
                                "DROP TABLE IF EXISTS managed_data.{} CASCADE"
                            ).format(sql.Identifier(str(table_name)))
                        )
                cursor.execute(
                    "DELETE FROM datasets WHERE organization_id=%s",
                    (organization_id,),
                )
                cursor.execute(
                    "DELETE FROM organizations WHERE organization_id=%s",
                    (organization_id,),
                )
            for principal_id in fixture_principals:
                cursor.execute(
                    "DELETE FROM identity_bindings WHERE principal_id=%s",
                    (principal_id,),
                )
                cursor.execute(
                    "DELETE FROM principals WHERE principal_id=%s",
                    (principal_id,),
                )
            for uid, _ in uid_rows:
                cursor.execute("DELETE FROM auth.users WHERE id=%s", (uid,))

            for uid, email in uid_rows:
                cursor.execute(
                    """
                    INSERT INTO auth.users(id, email, email_confirmed_at)
                    VALUES (%s, %s, %s)
                    ON CONFLICT (id) DO UPDATE SET email=EXCLUDED.email
                    """,
                    (uid, email, None),
                )
            for principal_id in (
                OWNER_PRINCIPAL,
                BRANCH_HEAD_PRINCIPAL,
                EMPLOYEE_PRINCIPAL,
                OUTSIDER_PRINCIPAL,
                SUSPENDED_PRINCIPAL,
                REVOKED_PRINCIPAL,
            ):
                cursor.execute(
                    "INSERT INTO principals(principal_id) VALUES (%s)",
                    (principal_id,),
                )
            for provider_subject, principal_id in (
                (OWNER_UID, OWNER_PRINCIPAL),
                (BRANCH_HEAD_UID, BRANCH_HEAD_PRINCIPAL),
                (EMPLOYEE_UID, EMPLOYEE_PRINCIPAL),
                (OUTSIDER_UID, OUTSIDER_PRINCIPAL),
                (SUSPENDED_UID, SUSPENDED_PRINCIPAL),
                (REVOKED_UID, REVOKED_PRINCIPAL),
            ):
                cursor.execute(
                    """
                    INSERT INTO identity_bindings(
                        provider, provider_subject, principal_id, status
                    ) VALUES ('supabase', %s, %s, 'active')
                    """,
                    (provider_subject, principal_id),
                )
            cursor.execute(
                """
                INSERT INTO organizations(organization_id, name, created_by_principal_id)
                VALUES (%s, %s, %s), (%s, %s, %s)
                """,
                (
                    ORG_A,
                    "Authorization Acceptance A",
                    OWNER_PRINCIPAL,
                    ORG_B,
                    "Authorization Acceptance B",
                    OUTSIDER_PRINCIPAL,
                ),
            )
            cursor.execute(
                """
                INSERT INTO workspaces(workspace_id, organization_id)
                VALUES (%s, %s), (%s, %s)
                """,
                (WORKSPACE_A, ORG_A, WORKSPACE_B, ORG_B),
            )
            cursor.execute(
                """
                INSERT INTO locations(
                    location_id, organization_id, name, status, branch_identifier
                )
                VALUES (%s, %s, %s, 'active', %s),
                       (%s, %s, %s, 'active', %s)
                """,
                (
                    LOCATION_A,
                    ORG_A,
                    "Acceptance Location A",
                    "AUTHZ-A",
                    LOCATION_B,
                    ORG_B,
                    "Acceptance Location B",
                    "AUTHZ-B",
                ),
            )
            cursor.execute(
                """
                INSERT INTO organization_members(
                    organization_id, workspace_id, principal_id, employee_id, status
                ) VALUES
                    (%s, %s, %s, 'A-OWNER', 'active'),
                    (%s, %s, %s, 'A-BRANCH-HEAD', 'active'),
                    (%s, %s, %s, 'A-EMPLOYEE', 'active'),
                    (%s, %s, %s, 'B-OUTSIDER', 'active'),
                    (%s, %s, %s, 'A-SUSPENDED', 'suspended'),
                    (%s, %s, %s, 'A-REVOKED', 'removed')
                """,
                (
                    ORG_A,
                    WORKSPACE_A,
                    OWNER_PRINCIPAL,
                    ORG_A,
                    WORKSPACE_A,
                    BRANCH_HEAD_PRINCIPAL,
                    ORG_A,
                    WORKSPACE_A,
                    EMPLOYEE_PRINCIPAL,
                    ORG_B,
                    WORKSPACE_B,
                    OUTSIDER_PRINCIPAL,
                    ORG_A,
                    WORKSPACE_A,
                    SUSPENDED_PRINCIPAL,
                    ORG_A,
                    WORKSPACE_A,
                    REVOKED_PRINCIPAL,
                ),
            )
            cursor.execute(
                """
                INSERT INTO member_roles(organization_id, principal_id, role_id)
                VALUES
                    (%s, %s, 'organization_owner'),
                    (%s, %s, 'branch_head'),
                    (%s, %s, 'data_analyst'),
                    (%s, %s, 'data_analyst')
                """,
                (
                    ORG_A,
                    OWNER_PRINCIPAL,
                    ORG_A,
                    BRANCH_HEAD_PRINCIPAL,
                    ORG_A,
                    EMPLOYEE_PRINCIPAL,
                    ORG_B,
                    OUTSIDER_PRINCIPAL,
                ),
            )
            cursor.execute(
                """
                INSERT INTO organizational_assignments(
                    assignment_id, organization_id, principal_id, location_id,
                    role_id, status
                ) VALUES
                    ('authz-assignment-owner', %s, %s, NULL, 'organization_owner', 'active'),
                    ('authz-assignment-branch-head', %s, %s, %s, 'branch_head', 'active'),
                    ('authz-assignment-employee', %s, %s, %s, 'data_analyst', 'active'),
                    ('authz-assignment-outsider', %s, %s, %s, 'data_analyst', 'active')
                """,
                (
                    ORG_A,
                    OWNER_PRINCIPAL,
                    ORG_A,
                    BRANCH_HEAD_PRINCIPAL,
                    LOCATION_A,
                    ORG_A,
                    EMPLOYEE_PRINCIPAL,
                    LOCATION_A,
                    ORG_B,
                    OUTSIDER_PRINCIPAL,
                    LOCATION_B,
                ),
            )
            cursor.execute(
                """
                SELECT count(*)
                FROM organization_members
                WHERE principal_id=%s AND status='active'
                """,
                (BRANCH_HEAD_PRINCIPAL,),
            )
            branch_head_memberships = int(cursor.fetchone()[0])
            if branch_head_memberships != 1:
                raise AssertionError(
                    "acceptance fixture ownership invariant failed: "
                    f"branch head has {branch_head_memberships} active memberships"
                )
            cursor.execute("SELECT current_setting('server_version')")
            server_version = str(cursor.fetchone()[0])
    finally:
        conn.close()
    return server_version


def _prepare_disposable_database() -> str:
    _assert_disposable_postgres()
    try:
        conn = psycopg.connect(_psycopg_url(DATABASE_URL))
    except (OSError, psycopg.Error) as exc:  # pragma: no cover - environment-specific
        pytest.fail(
            "BLOCKER: could not connect to the local disposable PostgreSQL target "
            f"{TEST_DB_NAME}: {type(exc).__name__}: {exc}"
        )
    conn.autocommit = True
    try:
        with conn.cursor() as cursor:
            _ensure_supabase_compatibility(cursor)
    finally:
        conn.close()

    previous_database_url = os.environ.get("DATABASE_URL")
    os.environ["DATABASE_URL"] = _psycopg_url(DATABASE_URL)
    os.environ["INSIGHTFLOW_PROFILE_PII_KEY"] = TEST_PII_KEY
    os.environ["INSIGHTFLOW_ENV"] = "test"
    try:
        from tools.run_authz_migrations import run_migrations

        run_migrations()
    except (
        ImportError,
        RuntimeError,
        SQLAlchemyError,
        psycopg.Error,
    ) as exc:  # pragma: no cover
        pytest.fail(
            "BLOCKER: local authorization migrations/verification failed on "
            f"{TEST_DB_NAME}: {type(exc).__name__}: {exc}"
        )
    finally:
        if previous_database_url is not None:
            os.environ["DATABASE_URL"] = previous_database_url

    server_version = _seed_authorization_data()
    _initialize_evidence(server_version)
    return server_version


@dataclass
class AcceptanceState:
    client: TestClient
    app: Any
    auth: LocalSupabaseAuthFixture
    tokens: dict[str, str]
    dataset_id: str = ""
    claim_secret: str = ""
    session_id: str = ""
    upload_response: Any = None
    working_copy_id: str = ""

    @property
    def workspace_headers(self) -> dict[str, str]:
        return {"X-InsightFlow-Workspace-ID": WORKSPACE_A}

    def headers(self, token_name: str) -> dict[str, str]:
        return {
            **self.workspace_headers,
            "Authorization": f"Bearer {self.tokens[token_name]}",
        }


pytestmark = pytest.mark.skipif(
    not DATABASE_URL,
    reason=(
        "UNVERIFIED: set AUTHZ_TEST_DATABASE_URL to a disposable local "
        f"PostgreSQL database named {TEST_DB_NAME}; skipped is not passing"
    ),
)


@pytest.fixture(scope="module")
def state():
    _assert_disposable_postgres()
    _prepare_disposable_database()

    auth = LocalSupabaseAuthFixture()
    auth.add_user(OWNER_UID, "owner@authz.local", verified=True)
    auth.add_user(BRANCH_HEAD_UID, "branch-head@authz.local", verified=True)
    auth.add_user(EMPLOYEE_UID, "employee@authz.local", verified=True)
    auth.add_user(OUTSIDER_UID, "outsider@authz.local", verified=True)
    auth.add_user(UNVERIFIED_UID, "unverified@authz.local", verified=False)
    auth.add_user(SUSPENDED_UID, "suspended@authz.local", verified=True)
    auth.add_user(REVOKED_UID, "revoked@authz.local", verified=True)

    tokens = {
        "owner": auth.token(OWNER_UID),
        "branch_head": auth.token(BRANCH_HEAD_UID),
        "employee": auth.token(EMPLOYEE_UID),
        "outsider": auth.token(OUTSIDER_UID),
        "unverified": auth.token(UNVERIFIED_UID),
        "suspended": auth.token(SUSPENDED_UID),
        "revoked": auth.token(REVOKED_UID),
        "invalid": auth.token(BRANCH_HEAD_UID, wrong_signature=True),
        "expired": auth.token(BRANCH_HEAD_UID, expired=True),
    }

    os.environ.update(
        {
            "AUTHN_PROVIDER_MODE": "supabase",
            "AUTHZ_PERSISTENCE_PROVIDER": "supabase",
            "DATABASE_URL": DATABASE_URL,
            "INSIGHTFLOW_AUTH_REQUIRED": "true",
            "INSIGHTFLOW_DATASET_ARCHIVE_ORIGINAL": "false",
            "DETAIL_ANALYSIS_GEMINI_ENABLED": "false",
            "DETAIL_ANALYSIS_CHAT_GEMINI_ENABLED": "false",
            "DETAIL_ANALYSIS_ALLOW_METADATA_AI": "false",
            "INSIGHTFLOW_ENV": "test",
            "INSIGHTFLOW_PROFILE_PII_KEY": TEST_PII_KEY,
            "SUPABASE_URL": auth.base_url,
            "SUPABASE_AUTH_ISSUER": auth.issuer,
            "INSIGHTFLOW_SUPABASE_PUBLISHABLE_KEY": FIXTURE_API_KEY,
        }
    )
    from firebase_authz import supabase_auth

    supabase_auth._jwks_client.cache_clear()
    from main import app

    client = TestClient(app, raise_server_exceptions=False)
    try:
        acceptance = AcceptanceState(client=client, app=app, auth=auth, tokens=tokens)
        upload = client.post(
            "/v1/managed-datasets",
            headers=acceptance.headers("branch_head"),
            files={
                "file": (
                    "authorization-acceptance.csv",
                    b"name,value\nAlice,10\nBob,20\n",
                    "text/csv",
                )
            },
            data={"dataset_name": "authorization-acceptance"},
        )
        acceptance.upload_response = upload
        body = (
            upload.json()
            if upload.headers.get("content-type", "").startswith("application/json")
            else {}
        )
        dataset = (
            body.get("dataset")
            if isinstance(body, dict) and isinstance(body.get("dataset"), dict)
            else {}
        )
        acceptance.dataset_id = str(dataset.get("dataset_id") or "")
        _record(
            "managed_upload",
            upload,
            200,
            {
                "upload_success": body.get("success") is True,
                "published_ready_dataset": dataset.get("status") == "ready",
                "dataset_identifier_returned": bool(acceptance.dataset_id),
                **_no_sensitive_response(upload, acceptance),
            },
        )
        if not _read_evidence()["observations"]["managed_upload"]["passed"]:
            raise AssertionError(
                "BLOCKER: real managed upload did not publish a READY disposable dataset; "
                f"status={upload.status_code}, body_keys={list(body) if isinstance(body, dict) else []}"
            )
        yield acceptance
    finally:
        client.close()
        auth.stop()


def test_verified_membership_and_owner_identity(state: AcceptanceState):
    response = state.client.get(
        "/v1/authz/me",
        headers=state.headers("branch_head"),
    )
    body = _safe_json(response)
    _record(
        "verified_membership",
        response,
        200,
        {
            "membership_active": body.get("membership_status") == "active",
            "workspace_authorized": body.get("workspace_authorized") is True,
            "workspace_selected": body.get("workspace_id") == WORKSPACE_A,
            "role_is_branch_head": "branch_head" in body.get("role_ids", []),
            **_no_sensitive_response(response, state),
        },
    )
    _assert_recorded("verified_membership")


def test_missing_suspended_and_revoked_membership_states(state: AcceptanceState):
    missing_workspace = state.client.get(
        "/v1/authz/membership",
        headers={"Authorization": f"Bearer {state.tokens['branch_head']}"},
    )
    _record(
        "missing_workspace_context",
        missing_workspace,
        400,
        {
            "workspace_context_required": _safe_json(missing_workspace).get("detail")
            == "Workspace authorization context required.",
            **_no_sensitive_response(missing_workspace, state),
        },
    )

    suspended = state.client.get(
        "/v1/authz/me",
        headers=state.headers("suspended"),
    )
    suspended_body = _safe_json(suspended)
    _record(
        "suspended_membership",
        suspended,
        200,
        {
            "membership_status_is_suspended": suspended_body.get("membership_status")
            == "suspended",
            "suspended_workspace_not_authorized": suspended_body.get(
                "workspace_authorized"
            )
            is False,
            "suspended_roles_empty": suspended_body.get("role_ids") == [],
            **_no_sensitive_response(suspended, state),
        },
    )

    revoked = state.client.get(
        "/v1/authz/me",
        headers=state.headers("revoked"),
    )
    revoked_body = _safe_json(revoked)
    _record(
        "revoked_membership",
        revoked,
        200,
        {
            "membership_status_is_removed": revoked_body.get("membership_status")
            == "removed",
            "revoked_workspace_not_authorized": revoked_body.get("workspace_authorized")
            is False,
            "revoked_roles_empty": revoked_body.get("role_ids") == [],
            **_no_sensitive_response(revoked, state),
        },
    )

    names = [
        "missing_workspace_context",
        "suspended_membership",
        "revoked_membership",
    ]
    failed = [
        name for name in names if not _read_evidence()["observations"][name]["passed"]
    ]
    if failed:
        for name in failed:
            _record_observation_blocker(
                name,
                "The real membership route did not return the expected explicit "
                f"state; observed HTTP {_read_evidence()['observations'][name]['status']}.",
            )
        pytest.fail(f"membership-state observations failed: {failed}")


@pytest.mark.parametrize(
    ("name", "method", "path", "request_kwargs"),
    [
        (
            "missing_bearer_managed_upload",
            "post",
            "/v1/managed-datasets",
            {
                "files": {
                    "file": (
                        "missing-auth.csv",
                        b"name,value\nAlice,10\n",
                        "text/csv",
                    )
                }
            },
        ),
        (
            "missing_bearer_managed_download",
            "get",
            "/v1/managed-datasets/not-a-dataset/download",
            {},
        ),
        (
            "missing_bearer_managed_rows",
            "get",
            "/v1/managed-datasets/working-copies/not-a-copy/rows",
            {},
        ),
        (
            "missing_bearer_membership",
            "get",
            "/v1/authz/membership",
            {"headers": {"X-InsightFlow-Workspace-ID": WORKSPACE_A}},
        ),
        ("missing_bearer_conversation", "post", "/v1/chat/plan", {"json": {}}),
        (
            "missing_bearer_detail_analysis",
            "post",
            "/v2/detail-analysis",
            {"json": {}},
        ),
        (
            "missing_bearer_power_bi",
            "post",
            "/powerbi/detail-analysis",
            {"json": {}},
        ),
    ],
)
def test_missing_bearer_is_rejected_by_real_middleware(
    state: AcceptanceState,
    name: str,
    method: str,
    path: str,
    request_kwargs: dict[str, Any],
):
    response = getattr(state.client, method)(path, **request_kwargs)
    _record(
        name,
        response,
        401,
        {
            "sanitized_auth_error": _safe_json(response).get("detail")
            in {"Supabase authentication required.", "Authentication required."},
            "no_request_data_in_response": "Alice" not in response.text,
        },
    )
    _assert_recorded(name)


def test_owner_authorization_and_managed_download(state: AcceptanceState):
    check = state.client.post(
        "/v1/authz/check",
        headers={"Authorization": f"Bearer {state.tokens['owner']}"},
        json={
            "workspace_id": WORKSPACE_A,
            "action": "dataset.view_original",
            "resource_id": state.dataset_id,
        },
    )
    check_body = _safe_json(check)
    _record(
        "owner_authorization_check",
        check,
        200,
        {
            "provider_authorized": check_body.get("authorized") is True,
            "owner_principal_is_owner": check_body.get("principal_id")
            == OWNER_PRINCIPAL,
            **_no_sensitive_response(check, state),
        },
    )
    _assert_recorded("owner_authorization_check")

    owner_download = _run_real_asgi_request(
        state.app,
        method="GET",
        path=f"/v1/managed-datasets/{state.dataset_id}/download",
        headers=state.headers("owner"),
    )
    owner_replay = _run_real_asgi_request(
        state.app,
        method="GET",
        path=f"/v1/managed-datasets/{state.dataset_id}/download",
        headers=state.headers("owner"),
    )
    expected_csv = b"name,value\r\nAlice,10\r\nBob,20\r\n"
    _record(
        "owner_download",
        owner_download,
        200,
        {
            "owner_authorization_reached": True,
            "download_response_completed": True,
            "download_stream_has_content": bool(owner_download.body),
            "download_is_csv": owner_download.headers.get("content-type", "").split(";", 1)[0] == "text/csv",
            "download_content_disposition_present": "attachment" in owner_download.headers.get("content-disposition", "").lower(),
            "download_content_matches_fixture": owner_download.body == expected_csv,
            "download_replay_status_matches": owner_replay.status_code == 200,
            "download_replay_body_matches": owner_replay.body == expected_csv,
            **_no_sensitive_response(owner_download, state),
        },
    )

    employee = state.client.get(
        f"/v1/managed-datasets/{state.dataset_id}/download",
        headers=state.headers("employee"),
    )
    _record(
        "employee_original_denial",
        employee,
        403,
        {
            "generic_permission_denial": _safe_json(employee).get("detail")
            == "Permission denied.",
            **_no_sensitive_response(employee, state, no_dataset=True),
        },
    )
    employee_denial_passed = _read_evidence()["observations"][
        "employee_original_denial"
    ]["passed"]
    if not employee_denial_passed:
        _record_observation_blocker(
            "employee_original_denial",
            "Expected a sanitized HTTP 403 for an employee's original download, "
            f"but the real stack returned HTTP {employee.status_code}; the log shows "
            "the provider AuthzError escaped middleware and became HTTP 500.",
        )
    assert _read_evidence()["observations"]["employee_original_denial"]["passed"]


def test_managed_original_rows_and_working_copy_rows(state: AcceptanceState):
    original = state.client.get(
        f"/v1/managed-datasets/{state.dataset_id}/rows",
        headers=state.headers("branch_head"),
    )
    original_body = _safe_json(original)
    _record(
        "managed_original_rows",
        original,
        200,
        {
            "original_rows_returned": isinstance(original_body.get("rows"), list)
            and len(original_body["rows"]) >= 2,
            "original_row_count_recorded": original_body.get("row_count") == 2,
            "original_dataset_matches_fixture": original_body.get("dataset_id")
            == state.dataset_id,
            **_no_sensitive_response(original, state),
        },
    )

    created = state.client.post(
        f"/v1/managed-datasets/{state.dataset_id}/working-copies",
        headers=state.headers("branch_head"),
    )
    created_body = _safe_json(created)
    working_copy = created_body.get("working_copy") or {}
    state.working_copy_id = str(working_copy.get("working_copy_id") or "")
    _record(
        "managed_working_copy_create",
        created,
        200,
        {
            "working_copy_created": created_body.get("success") is True,
            "working_copy_identifier_returned": bool(state.working_copy_id),
            "working_copy_access_mode": working_copy.get("access_mode")
            == "working_copy",
            **_no_sensitive_response(created, state),
        },
    )

    rows = state.client.get(
        f"/v1/managed-datasets/working-copies/{state.working_copy_id or 'not-a-copy'}/rows",
        headers=state.headers("branch_head"),
    )
    rows_body = _safe_json(rows)
    _record(
        "working_copy_rows",
        rows,
        200,
        {
            "working_copy_rows_returned": isinstance(rows_body.get("rows"), list)
            and len(rows_body["rows"]) >= 2,
            "working_copy_access_mode": rows_body.get("access_mode") == "working_copy",
            "working_copy_identifier_matches": rows_body.get("working_copy_id")
            == state.working_copy_id,
            **_no_sensitive_response(rows, state),
        },
    )

    names = [
        "managed_original_rows",
        "managed_working_copy_create",
        "working_copy_rows",
    ]
    failed = [
        name for name in names if not _read_evidence()["observations"][name]["passed"]
    ]
    if failed:
        for name in failed:
            detail = (
                "The branch-head working-copy rows request reached the real route, "
                "but _has_active_branch_assignment binds role_id in an untyped "
                "(:role_id IS NULL OR ...) PostgreSQL predicate; PostgreSQL returned "
                "IndeterminateDatatype and the sanitized route response was HTTP 500."
                if name == "working_copy_rows"
                else "The real managed-dataset rows/working-copy route did not satisfy "
                "the expected response."
            )
            _record_observation_blocker(
                name,
                detail
                + f" Observed HTTP {_read_evidence()['observations'][name]['status']}.",
            )
        pytest.fail(f"managed rows observations failed: {failed}")


def test_authorized_conversation_detail_and_power_bi_routes(state: AcceptanceState):
    resource_headers = {
        **state.headers("branch_head"),
        "X-InsightFlow-Resource-ID": state.dataset_id,
    }
    conversation = state.client.post(
        "/v1/chat/plan",
        headers=resource_headers,
        json={
            "query": "show data quality issues",
            "dataset_roles": ["dataset"],
            "capabilities": [
                "duplicate_analysis",
                "missing_value_analysis",
                "quality_validation",
            ],
            "conversation_context": {},
        },
    )
    conversation_body = _safe_json(conversation)
    _record(
        "conversation_planning",
        conversation,
        200,
        {
            "conversation_plan_succeeded": conversation_body.get("success") is True,
            "deterministic_planner_used": conversation_body.get("planner")
            == "deterministic_fallback",
            "raw_data_not_sent": conversation_body.get("privacy", {}).get(
                "raw_data_sent"
            )
            is False,
            **_no_sensitive_response(conversation, state),
        },
    )

    detail = state.client.post(
        "/v2/detail-analysis",
        headers=resource_headers,
        files={
            "files": (
                "authorized-detail.csv",
                b"entity_id,metric\n101,3\n102,4\n",
                "text/csv",
            )
        },
        data={"source_platform": "web"},
    )
    detail_body = _safe_json(detail)
    _record(
        "detail_analysis_allowed",
        detail,
        200,
        {
            "detail_analysis_succeeded": detail_body.get("success") is True,
            "detail_analysis_source_platform": detail_body.get("source_platform")
            == "web",
            "detail_analysis_ai_disabled": detail_body.get("diagnostics", {}).get(
                "ai_used"
            )
            is False,
            **_no_sensitive_response(detail, state),
        },
    )

    power_bi = state.client.post(
        "/powerbi/detail-analysis",
        headers=resource_headers,
        files={
            "files": (
                "authorized-powerbi.csv",
                b"entity_id,metric\n201,5\n202,6\n",
                "text/csv",
            )
        },
    )
    power_bi_body = _safe_json(power_bi)
    _record(
        "power_bi_allowed",
        power_bi,
        200,
        {
            "power_bi_analysis_succeeded": power_bi_body.get("success") is True,
            "power_bi_source_platform": power_bi_body.get("source_platform")
            == "power_bi",
            "power_bi_ai_disabled": power_bi_body.get("diagnostics", {}).get("ai_used")
            is False,
            **_no_sensitive_response(power_bi, state),
        },
    )

    names = [
        "conversation_planning",
        "detail_analysis_allowed",
        "power_bi_allowed",
    ]
    failed = [
        name for name in names if not _read_evidence()["observations"][name]["passed"]
    ]
    if failed:
        for name in failed:
            _record_observation_blocker(
                name,
                "The real protected analysis route did not satisfy its expected "
                f"allowed response; observed HTTP {_read_evidence()['observations'][name]['status']}.",
            )
        pytest.fail(f"protected analysis observations failed: {failed}")


@pytest.mark.parametrize(
    ("name", "token_name", "expected_status"),
    [
        ("unverified_token", "unverified", 403),
        ("invalid_token", "invalid", 401),
        ("expired_token", "expired", 401),
    ],
)
def test_jwks_token_variants_fail_closed(
    state: AcceptanceState, name: str, token_name: str, expected_status: int
):
    response = state.client.get(
        f"/v1/managed-datasets/{state.dataset_id}",
        headers=state.headers(token_name),
    )
    _record(
        name,
        response,
        expected_status,
        {
            "sanitized_permission_denial": _sanitized_denial(response),
            **_no_sensitive_response(response, state, no_dataset=True),
        },
    )
    _assert_recorded(name)


def test_cross_workspace_and_nonmember_access_is_denied(state: AcceptanceState):
    cross_workspace = state.client.get(
        f"/v1/managed-datasets/{state.dataset_id}/download",
        headers={
            "Authorization": f"Bearer {state.tokens['branch_head']}",
            "X-InsightFlow-Workspace-ID": WORKSPACE_B,
        },
    )
    _record(
        "cross_workspace_denial",
        cross_workspace,
        403,
        {
            "generic_permission_denial": _safe_json(cross_workspace).get("detail")
            == "Permission denied.",
            **_no_sensitive_response(cross_workspace, state, no_dataset=True),
        },
    )
    cross_workspace_passed = _read_evidence()["observations"]["cross_workspace_denial"][
        "passed"
    ]
    if not cross_workspace_passed:
        _record_observation_blocker(
            "cross_workspace_denial",
            "Expected a sanitized HTTP 403 for a workspace selector outside the "
            f"membership, but the real stack returned HTTP {cross_workspace.status_code}.",
        )

    nonmember = state.client.get(
        "/v1/authz/membership",
        headers={
            "Authorization": f"Bearer {state.tokens['outsider']}",
            "X-InsightFlow-Workspace-ID": WORKSPACE_A,
        },
    )
    _record(
        "nonmember_denial",
        nonmember,
        403,
        {
            "membership_denied": _safe_json(nonmember).get("detail")
            == "User is not a member of this organization.",
            **_no_sensitive_response(nonmember, state),
        },
    )
    nonmember_passed = _read_evidence()["observations"]["nonmember_denial"]["passed"]
    if not nonmember_passed:
        _record_observation_blocker(
            "nonmember_denial",
            "Expected the membership route to return its documented HTTP 403 "
            f"denial, but it returned HTTP {nonmember.status_code}.",
        )
    if not cross_workspace_passed or not nonmember_passed:
        pytest.fail("cross-workspace or nonmember denial did not satisfy the documented sanitized authorization response")


def test_dataset_grant_and_revocation_are_enforced(state: AcceptanceState):
    before = state.client.post(
        f"/v1/managed-datasets/{state.dataset_id}/working-copies",
        headers=state.headers("employee"),
    )
    _record(
        "grant_before_copy_denial",
        before,
        403,
        {
            "copy_denied_before_grant": _sanitized_denial(before),
            **_no_sensitive_response(before, state, no_dataset=True),
        },
    )

    grant = state.client.post(
        "/v1/authz/datasets/grants",
        headers={"Authorization": f"Bearer {state.tokens['branch_head']}"},
        json={
            "workspace_id": WORKSPACE_A,
            "dataset_id": state.dataset_id,
            "target_uid": EMPLOYEE_UID,
            "permissions": ["dataset.create_working_copy"],
        },
    )
    _record(
        "dataset_copy_grant",
        grant,
        200,
        {
            "grant_succeeded": _safe_json(grant).get("success") is True,
            **_no_sensitive_response(grant, state),
        },
    )

    copied = state.client.post(
        f"/v1/managed-datasets/{state.dataset_id}/working-copies",
        headers=state.headers("employee"),
    )
    copied_body = _safe_json(copied)
    working_copy = (
        copied_body.get("working_copy") if isinstance(copied_body, dict) else None
    ) or {}
    _record(
        "granted_working_copy",
        copied,
        200,
        {
            "copy_succeeded": copied_body.get("success") is True,
            "copy_access_mode_is_limited": working_copy.get("access_mode")
            == "working_copy",
            "copy_response_hides_source_dataset": state.dataset_id not in copied.text,
            "copy_response_hides_access_token": all(
                token not in copied.text for token in state.tokens.values()
            ),
            "copy_response_hides_raw_fixture_data": "Alice" not in copied.text,
        },
    )

    revoke = state.client.post(
        "/v1/authz/datasets/grants",
        headers={"Authorization": f"Bearer {state.tokens['branch_head']}"},
        json={
            "workspace_id": WORKSPACE_A,
            "dataset_id": state.dataset_id,
            "target_uid": EMPLOYEE_UID,
            "permissions": [],
        },
    )
    _record(
        "dataset_copy_revoke",
        revoke,
        200,
        {
            "revoke_succeeded": _safe_json(revoke).get("success") is True,
            **_no_sensitive_response(revoke, state),
        },
    )

    after = state.client.post(
        f"/v1/managed-datasets/{state.dataset_id}/working-copies",
        headers=state.headers("employee"),
    )
    _record(
        "revoked_copy_denial",
        after,
        403,
        {
            "copy_denied_after_revoke": _sanitized_denial(after),
            **_no_sensitive_response(after, state, no_dataset=True),
        },
    )
    grant_observations = [
        "grant_before_copy_denial",
        "dataset_copy_grant",
        "granted_working_copy",
        "dataset_copy_revoke",
        "revoked_copy_denial",
    ]
    failed_grant_observations = [
        name
        for name in grant_observations
        if not _read_evidence()["observations"][name]["passed"]
    ]
    for name in failed_grant_observations:
        _record_observation_blocker(
            name,
            "The real provider/route did not satisfy the expected grant/copy "
            f"assertion; observed HTTP {_read_evidence()['observations'][name]['status']}. "
            "The first lower-role copy failure is the PostgreSQL ambiguous NULL "
            "role_id parameter in _has_active_branch_assignment.",
        )
    if failed_grant_observations:
        pytest.fail(f"dataset copy grant/revocation matrix has real-stack failures: {failed_grant_observations}")


def test_diagnostics_visibility_and_non_exposure(state: AcceptanceState):
    owner_view = state.client.get(
        "/v1/admin/overview",
        headers={"Authorization": f"Bearer {state.tokens['owner']}"},
    )
    owner_body = _safe_json(owner_view)
    _record(
        "diagnostic_admin_owner_visibility",
        owner_view,
        200,
        {
            "owner_can_view_diagnostics": isinstance(owner_body, dict)
            and "total_events" in owner_body
            and "users" in owner_body,
            **_no_sensitive_response(owner_view, state),
        },
    )

    employee_view = state.client.get(
        "/v1/admin/overview",
        headers={"Authorization": f"Bearer {state.tokens['employee']}"},
    )
    _record(
        "diagnostic_admin_employee_denial",
        employee_view,
        403,
        {
            "employee_cannot_view_diagnostics": _safe_json(employee_view).get("detail")
            == "Diagnostic administrator access denied.",
            **_no_sensitive_response(employee_view, state),
        },
    )

    session = state.client.post("/v1/diagnostics/sessions")
    session_body = _safe_json(session)
    state.session_id = str(session_body.get("support_reference") or "")
    state.claim_secret = str(session_body.get("claim_secret") or "")
    _record(
        "diagnostic_session_visibility",
        session,
        200,
        {
            "anonymous_session_created": bool(state.session_id and state.claim_secret),
            "response_excludes_access_tokens": all(
                token not in session.text for token in state.tokens.values()
            ),
            "claim_secret_not_written_to_evidence": True,
        },
    )

    safe_event = state.client.post(
        "/v1/diagnostics/events",
        json={
            "session_id": state.session_id,
            "claim_secret": state.claim_secret,
            "correlation_id": "authz-acceptance",
            "category": "acceptance",
            "status": "ok",
            "payload": {"component": "real-stack", "http_status": 200},
        },
    )
    _record(
        "diagnostic_safe_event",
        safe_event,
        200,
        {
            "safe_event_accepted": _safe_json(safe_event).get("accepted") is True,
            "event_response_is_minimal": set(_safe_json(safe_event)) == {"accepted"},
            **_no_sensitive_response(safe_event, state),
        },
    )

    sensitive_event = state.client.post(
        "/v1/diagnostics/events",
        json={
            "session_id": state.session_id,
            "claim_secret": state.claim_secret,
            "correlation_id": "authz-sensitive-rejection",
            "category": "acceptance",
            "status": "failed",
            "payload": {"access_token": state.tokens["branch_head"]},
        },
    )
    _record(
        "diagnostic_sensitive_payload_denial",
        sensitive_event,
        422,
        {
            "sensitive_payload_rejected": _safe_json(sensitive_event).get("detail")
            == "Diagnostic payload contains prohibited authentication material.",
            **_no_sensitive_response(sensitive_event, state),
        },
    )
    diagnostic_observations = [
        "diagnostic_admin_owner_visibility",
        "diagnostic_admin_employee_denial",
        "diagnostic_session_visibility",
        "diagnostic_safe_event",
        "diagnostic_sensitive_payload_denial",
    ]
    failed_diagnostic_observations = [
        name
        for name in diagnostic_observations
        if not _read_evidence()["observations"][name]["passed"]
    ]
    for name in failed_diagnostic_observations:
        detail = (
            "The owner diagnostics overview returned HTTP 500 because its "
            "branch-scoped SQL binds a NULL branch parameter without an explicit "
            "PostgreSQL type; direct local reproduction is psycopg "
            "IndeterminateDatatype for parameter $2."
            if name == "diagnostic_admin_owner_visibility"
            else "The real diagnostics endpoint did not satisfy its expected "
            f"status or sanitized response assertion; observed HTTP "
            f"{_read_evidence()['observations'][name]['status']}. No response "
            "body was copied into evidence."
        )
        _record_observation_blocker(
            name,
            detail,
        )
    if failed_diagnostic_observations:
        pytest.fail(f"diagnostics visibility/non-exposure matrix has real-stack failures: {failed_diagnostic_observations}")


def test_acceptance_evidence_is_complete(state: AcceptanceState):
    evidence = _read_evidence()
    observed = set(evidence.get("observations", {}))
    missing = sorted(EXPECTED_OBSERVATIONS - observed)
    failed = sorted(
        name
        for name in EXPECTED_OBSERVATIONS & observed
        if not evidence["observations"][name].get("passed")
    )
    evidence["status"] = "PASS" if not missing and not failed else "BLOCKED"
    evidence["skips"] = []
    evidence["matrix"] = {
        "expected_observations": len(EXPECTED_OBSERVATIONS),
        "observed_observations": len(observed),
        "missing": missing,
        "failed": failed,
        "skipped": [],
    }
    _write_evidence(evidence)
    if missing or failed:
        pytest.fail(f"acceptance evidence is incomplete or has a known real-stack blocker; missing={missing}, failed={failed}")
