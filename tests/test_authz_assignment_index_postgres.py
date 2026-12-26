"""Full migration-chain tests using a disposable PostgreSQL database only.

The only database URL read by this module is AUTHZ_TEST_DATABASE_URL. The CI
job points it at its local postgres:16 service and asserts the test database
name before pytest is invoked. Supabase-managed auth/storage schemas and roles
are provisioned as a test baseline; application-owned public tables are created
only by the real migration runner.
"""

import asyncio
import os
from pathlib import Path
from unittest.mock import patch

import pytest
from sqlalchemy import create_engine, text
from sqlalchemy.engine import make_url
from sqlalchemy.exc import IntegrityError

from tools import run_authz_migrations as runner


ROOT = Path(__file__).resolve().parents[1]
MIGRATIONS = ROOT / "migrations"
DATABASE_URL = os.environ.get("AUTHZ_TEST_DATABASE_URL", "").strip()
TEST_PROFILE_PII_KEY = "0000000000000000000000000000000000000000000000000000000000000000"

pytestmark = pytest.mark.skipif(
    not DATABASE_URL.startswith(("postgresql://", "postgresql+psycopg://")),
    reason="Requires the disposable PostgreSQL AUTHZ_TEST_DATABASE_URL supplied by CI.",
)


def _assert_disposable_test_url(url: str) -> None:
    parsed = make_url(url)
    assert parsed.database == "insightflow_authz_test", (
        "PostgreSQL integration tests may only use the dedicated test database."
    )
    assert parsed.host in {"localhost", "127.0.0.1", "::1", "postgres"}, (
        "PostgreSQL integration tests may only use a local CI database service."
    )


@pytest.fixture()
def postgres_engine(monkeypatch):
    monkeypatch.setenv("INSIGHTFLOW_PROFILE_PII_KEY", TEST_PROFILE_PII_KEY)
    _assert_disposable_test_url(DATABASE_URL)
    engine = create_engine(DATABASE_URL, future=True)
    with engine.begin() as conn:
        # This service DB is disposable. Reset it to an empty PostgreSQL public
        # schema plus the Supabase-managed prerequisites that exist before app
        # migrations are run. Never read DATABASE_URL or production secrets.
        conn.execute(text("DROP SCHEMA IF EXISTS managed_data CASCADE"))
        conn.execute(text("DROP SCHEMA IF EXISTS private CASCADE"))
        conn.execute(text("DROP SCHEMA IF EXISTS excel_handoff CASCADE"))
        conn.execute(text("DROP SCHEMA IF EXISTS storage CASCADE"))
        conn.execute(text("DROP SCHEMA IF EXISTS auth CASCADE"))
        conn.execute(text("DROP SCHEMA IF EXISTS public CASCADE"))
        conn.execute(text("CREATE SCHEMA public"))
        conn.execute(text("GRANT ALL ON SCHEMA public TO postgres"))

        conn.execute(text("""
            DO $roles$
            BEGIN
                IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
                    EXECUTE 'CREATE ROLE anon NOLOGIN';
                END IF;
                IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
                    EXECUTE 'CREATE ROLE authenticated NOLOGIN';
                END IF;
                IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'service_role') THEN
                    EXECUTE 'CREATE ROLE service_role NOLOGIN';
                END IF;
                IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'supabase_auth_admin') THEN
                    EXECUTE 'CREATE ROLE supabase_auth_admin NOLOGIN';
                END IF;
            END
            $roles$;
        """))

        # Supabase owns this event-trigger function outside the app migration
        # chain. Model the production prerequisite so the follow-up migration
        # can revoke its default PostgREST execution grants in this disposable DB.
        conn.execute(text("""
            CREATE FUNCTION public.rls_auto_enable()
            RETURNS event_trigger
            LANGUAGE plpgsql
            SECURITY DEFINER
            SET search_path TO 'pg_catalog'
            AS $$
            BEGIN
                RETURN;
            END;
            $$
        """))

        conn.execute(text("CREATE SCHEMA auth"))
        conn.execute(text("CREATE TABLE auth.users (id UUID PRIMARY KEY)"))
        conn.execute(text("""
            CREATE FUNCTION auth.uid() RETURNS UUID
            LANGUAGE SQL STABLE
            AS $$ SELECT NULL::UUID $$
        """))
        conn.execute(text("GRANT USAGE ON SCHEMA auth TO anon, authenticated, service_role, supabase_auth_admin"))
        conn.execute(text("GRANT EXECUTE ON FUNCTION auth.uid() TO anon, authenticated, service_role"))

        conn.execute(text("CREATE SCHEMA storage"))
        conn.execute(text("""
            CREATE TABLE storage.buckets (
                id TEXT PRIMARY KEY,
                name TEXT NOT NULL,
                public BOOLEAN NOT NULL DEFAULT FALSE,
                file_size_limit BIGINT,
                allowed_mime_types TEXT[]
            )
        """))
        conn.execute(text("""
            CREATE TABLE storage.objects (
                id UUID PRIMARY KEY DEFAULT gen_random_uuid(),
                bucket_id TEXT,
                name TEXT,
                metadata JSONB
            )
        """))
        conn.execute(text("ALTER TABLE storage.objects ENABLE ROW LEVEL SECURITY"))
        conn.execute(text("GRANT USAGE ON SCHEMA storage TO anon, authenticated, service_role"))
        conn.execute(text("GRANT SELECT, INSERT, UPDATE, DELETE ON storage.objects TO authenticated"))
    try:
        yield engine
    finally:
        engine.dispose()


def _history(engine):
    with engine.connect() as conn:
        return conn.execute(text("""
            SELECT version, applied_at
            FROM public.insightflow_schema_migrations
            ORDER BY version
        """)).all()


def _read_assignment_indexes(engine):
    with engine.connect() as conn:
        rows = conn.execute(text("""
            SELECT indexname, indexdef
            FROM pg_indexes
            WHERE schemaname = current_schema()
              AND tablename = 'organizational_assignments'
              AND indexname IN (
                'uq_active_manager_per_location',
                'uq_active_assignment_context'
              )
            ORDER BY indexname
        """)).all()
    return {row[0]: row[1] for row in rows}


def _seed_manager_assignments(engine):
    with engine.begin() as conn:
        conn.execute(text("""
            INSERT INTO principals (principal_id)
            VALUES ('person-a'), ('person-b')
        """))
        conn.execute(text("""
            INSERT INTO organizations (organization_id, name, created_by_principal_id)
            VALUES ('org-a', 'Test Org', 'person-a')
        """))
        conn.execute(text("""
            INSERT INTO workspaces (workspace_id, organization_id)
            VALUES ('workspace-a', 'org-a')
        """))
        conn.execute(text("""
            INSERT INTO organization_members
                (organization_id, workspace_id, principal_id, employee_id)
            VALUES
                ('org-a', 'workspace-a', 'person-a', 'EMP-A'),
                ('org-a', 'workspace-a', 'person-b', 'EMP-B')
        """))
        conn.execute(text("""
            INSERT INTO locations
                (location_id, organization_id, name, branch_identifier)
            VALUES ('branch-a', 'org-a', 'Branch A', 'BRANCH-A')
        """))
        conn.execute(text("""
            INSERT INTO organizational_assignments
                (assignment_id, organization_id, principal_id, location_id, role_id, status)
            VALUES
                ('assignment-a', 'org-a', 'person-a', 'branch-a', 'manager', 'active'),
                ('assignment-b', 'org-a', 'person-b', 'branch-a', 'manager', 'active')
        """))


def test_explicit_migration_runner_and_startup_are_separate(
    postgres_engine, monkeypatch
):
    # Replace only the connection factory with the isolated CI service engine.
    # migration_files(), apply_pending(), and all verifier functions remain real.
    monkeypatch.setattr(runner, "connect", lambda: postgres_engine)

    import main
    from core import db as core_db

    # main imports init_db by name, but the actual function uses core.db's
    # module-level engine. Bind that engine to the disposable PostgreSQL
    # service so this test exercises the real follow-up application DB setup.
    monkeypatch.setattr(core_db, "engine", postgres_engine)
    # main.py also retains the imported engine reference for readiness schema
    # verification; bind that reference to the same disposable database.
    monkeypatch.setattr(main, "engine", postgres_engine)
    actual_init_db = main.init_db
    startup_calls = []
    expected_versions = {path.stem for path in runner.migration_files()}

    def verified_application_db_init():
        # This assertion runs at the exact point main.py calls init_db; all
        # authz migrations and their history must already have committed.
        assert {row.version for row in _history(postgres_engine)} == expected_versions
        startup_calls.append("application-db-init")
        actual_init_db()

    monkeypatch.setattr(main, "init_db", verified_application_db_init)
    test_environment = {
        "AUTHZ_PERSISTENCE_PROVIDER": "supabase",
        "DATABASE_URL": DATABASE_URL,
    }

    # Migrations run only through the explicit runner command.
    with patch.dict(os.environ, test_environment, clear=False):
        runner.run_migrations()
        main._initialize_production_database()

    assert startup_calls == ["application-db-init"]

    # Every actual production-runner migration file should be represented in
    # history, including both 0011, both 0014, and both 0030 migrations.
    expected_versions = {path.stem for path in runner.migration_files()}
    first_history = _history(postgres_engine)
    assert {row.version for row in first_history} == expected_versions
    assert all(row.applied_at is not None for row in first_history)
    assert len(first_history) == len(expected_versions)

    # The explicit runner calls the same verifier functions used by production.
    indexes = _read_assignment_indexes(postgres_engine)
    assert "uq_active_manager_per_location" not in indexes
    assert "uq_active_assignment_context" in indexes
    runner.verify_organizational_structure(postgres_engine)
    runner.verify_profile_security(postgres_engine)
    runner.verify_employee_id_allocator(postgres_engine)
    runner.verify_managed_dataset_security(postgres_engine)

    # Assert supporting authorization objects created outside the runner's
    # compact EXPECTED_TABLES set, along with the external schemas/triggers.
    from sqlalchemy import inspect

    public_tables = set(inspect(postgres_engine).get_table_names())
    assert {
        "authorization_requests",
        "working_copy_assignments",
        "management_assignment_requests",
        "organization_employee_id_counters",
        "datasets",
        "dataset_versions",
        "dataset_columns",
        "dataset_rows",
        "dataset_change_proposals",
        "manager_dataset_upload_grants",
    } <= public_tables

    with postgres_engine.connect() as conn:
        proposal_security = conn.execute(text("""
            SELECT c.relrowsecurity,
                   EXISTS (
                     SELECT 1 FROM pg_policies p
                     WHERE p.schemaname='public' AND p.tablename='dataset_change_proposals'
                   ) AS has_client_policy
            FROM pg_class c
            JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname='public' AND c.relname='dataset_change_proposals'
        """)).one()
        assert proposal_security.relrowsecurity is True
        assert proposal_security.has_client_policy is False
        assert conn.execute(text("SELECT has_schema_privilege('anon', 'managed_data', 'USAGE')")).scalar_one() is False


        assert conn.execute(text("SELECT has_schema_privilege('authenticated', 'managed_data', 'USAGE')")).scalar_one() is False
        ready_policies = {
            row[0]: row[1]
            for row in conn.execute(text("""
                SELECT tablename, qual FROM pg_policies
                WHERE schemaname='public'
                  AND tablename IN ('dataset_versions', 'dataset_columns', 'dataset_rows')
                  AND policyname IN (
                    'managed_dataset_versions_select',
                    'managed_dataset_columns_select',
                    'managed_dataset_rows_select'
                  )
            """))
        }
        assert set(ready_policies) == {'dataset_versions', 'dataset_columns', 'dataset_rows'}
        assert all(qual and 'ready' in qual.lower() for qual in ready_policies.values())
        proposal_columns = {
            row[0] for row in conn.execute(text("""
                SELECT column_name FROM information_schema.columns
                WHERE table_schema='public' AND table_name='dataset_change_proposals'
            """))
        }
        assert {
            "proposal_id", "organization_id", "workspace_id", "dataset_id",
            "location_id", "candidate_version_pk", "submitted_by_principal_id",
            "base_version_id", "status", "submitted_at", "reviewed_by_principal_id",
            "reviewed_at", "decision_note", "file_hash", "file_size",
            "dataset_kind", "upload_grant_id",
        } <= proposal_columns
        pending_index = conn.execute(text("""
            SELECT indexdef FROM pg_indexes
            WHERE schemaname='public' AND indexname='uq_dataset_change_pending_content'
        """)).scalar_one_or_none()
        assert pending_index is not None
        assert "WHERE (status = 'pending'::text)" in pending_index or "WHERE status = 'pending'::text" in pending_index
        branch_fk = conn.execute(text("""
            SELECT 1 FROM pg_constraint
            WHERE conname='fk_dataset_change_proposal_branch' AND contype='f'
        """)).scalar_one_or_none()
        assert branch_fk == 1

        grant_security = conn.execute(text("""
            SELECT c.relrowsecurity,
                   EXISTS (
                     SELECT 1 FROM pg_policies p
                     WHERE p.schemaname='public'
                       AND p.tablename='manager_dataset_upload_grants'
                   ) AS has_client_policy
            FROM pg_class c
            JOIN pg_namespace n ON n.oid=c.relnamespace
            WHERE n.nspname='public' AND c.relname='manager_dataset_upload_grants'
        """)).one()
        assert grant_security.relrowsecurity is True
        assert grant_security.has_client_policy is False
        assert conn.execute(text(
            "SELECT has_table_privilege('anon', 'public.manager_dataset_upload_grants', 'SELECT')"
        )).scalar_one() is False
        assert conn.execute(text(
            "SELECT has_table_privilege('authenticated', 'public.manager_dataset_upload_grants', 'INSERT')"
        )).scalar_one() is False
        assert conn.execute(text("""
            SELECT EXISTS (
                SELECT 1 FROM role_permissions
                WHERE role_id='manager' AND permission_id='dataset.propose'
            )
        """)).scalar_one() is False
        grant_index = conn.execute(text("""
            SELECT indexdef FROM pg_indexes
            WHERE schemaname='public' AND indexname='uq_manager_upload_grant_active'
        """)).scalar_one_or_none()
        assert grant_index is not None and "revoked_at IS NULL" in grant_index
    with postgres_engine.connect() as conn:
        schemas = {
            row[0] for row in conn.execute(text("""
                SELECT schema_name FROM information_schema.schemata
                WHERE schema_name IN ('auth', 'storage', 'private', 'managed_data')
            """))
        }
        assert schemas == {"auth", "storage", "private", "managed_data"}
        trigger_names = {
            row[0] for row in conn.execute(text("""
                SELECT t.tgname
                FROM pg_trigger t
                JOIN pg_class c ON c.oid = t.tgrelid
                JOIN pg_namespace n ON n.oid = c.relnamespace
                WHERE NOT t.tgisinternal
            """))
        }
        assert {
            "insightflow_cleanup_deleted_auth_user",
            "organizational_assignments_single_active_branch",
            "insightflow_cleanup_orphaned_branch_organization",
        } <= trigger_names

    # Verify the history-aware apply path reports every version as completed.
    applied_again, already_applied = runner.apply_pending(postgres_engine)
    assert applied_again == []
    assert set(already_applied) == expected_versions
    assert {row.version for row in _history(postgres_engine)} == expected_versions

    # Run the actual production initialization path a second time. It must not
    # reapply completed SQL and must still complete before the app DB init.
    with patch.dict(os.environ, test_environment, clear=False):
        main._initialize_production_database()
    assert startup_calls == ["application-db-init", "application-db-init"]
    assert {row.version for row in _history(postgres_engine)} == expected_versions

    # The real migrated constraints allow two principals to be active Managers
    # at the same location, but still reject a duplicate active context.
    _seed_manager_assignments(postgres_engine)
    with postgres_engine.connect() as conn:
        managers = conn.execute(text("""
            SELECT count(*)
            FROM organizational_assignments
            WHERE organization_id = 'org-a'
              AND location_id = 'branch-a'
              AND role_id = 'manager'
              AND status = 'active'
        """)).scalar_one()
    assert managers == 2

    with pytest.raises(IntegrityError):
        with postgres_engine.begin() as conn:
            conn.execute(text("""
                INSERT INTO organizational_assignments
                    (assignment_id, organization_id, principal_id, location_id, role_id, status)
                VALUES ('assignment-a-duplicate', 'org-a', 'person-a', 'branch-a', 'manager', 'active')
            """))


@pytest.mark.parametrize(
    ("index_change", "expected_error"),
    [
        (
            "DROP INDEX public.uq_active_assignment_context",
            "Missing uq_active_assignment_context",
        ),
        (
            "DROP INDEX public.uq_active_assignment_context; "
            "CREATE UNIQUE INDEX uq_active_manager_per_location "
            "ON public.organizational_assignments (organization_id, location_id) "
            "WHERE status = 'active' AND role_id = 'manager'",
            "Obsolete uq_active_manager_per_location",
        ),
    ],
)
def test_production_migration_runner_rejects_invalid_assignment_index(
    postgres_engine, monkeypatch, index_change, expected_error
):
    """The actual startup runner must fail closed on stale/missing live indexes."""
    monkeypatch.setattr(runner, "connect", lambda: postgres_engine)
    monkeypatch.setattr(runner, "connect", lambda: postgres_engine)
    runner.run_migrations()

    with postgres_engine.begin() as conn:
        # Only mutate this disposable PostgreSQL fixture after a valid migration
        # chain has been installed; never point this fixture at production.
        for statement in index_change.split("; "):
            conn.exec_driver_sql(statement)

    with pytest.raises(RuntimeError, match=expected_error):
        runner.run_migrations()


def test_fastapi_lifespan_runs_required_initialization_before_serving(monkeypatch):
    import main

    calls = []
    monkeypatch.setattr(
        main, "_initialize_production_database", lambda: calls.append("initialized")
    )

    async def exercise_lifespan():
        async with main.app.router.lifespan_context(main.app):
            assert calls == ["initialized"]

    asyncio.run(exercise_lifespan())
    assert calls == ["initialized"]


def test_profile_pii_legacy_backfill_and_duplicate_proof_guard(postgres_engine, monkeypatch):
    """Legacy plaintext values are encrypted, removed, and remain duplicate-checkable."""
    monkeypatch.setattr(runner, "connect", lambda: postgres_engine)
    runner.run_migrations()
    _seed_manager_assignments(postgres_engine)

    with postgres_engine.begin() as conn:
        conn.execute(text("""
            INSERT INTO organization_member_profiles
                (organization_id, principal_id, full_name, email, country, country_code,
                 id_proof_type, id_proof_provided_at)
            VALUES
                ('org-a', 'person-a', 'Legacy Person', 'legacy@example.com',
                 'India', 'IN', 'Passport', now())
        """))
        # Recreate the old schema columns to simulate a pre-0039 production row.
        conn.exec_driver_sql("""
            ALTER TABLE organization_member_profiles
              ADD COLUMN phone_e164 TEXT,
              ADD COLUMN id_proof_number TEXT
        """)
        conn.execute(text("""
            UPDATE organization_member_profiles
            SET phone_e164='+919876543210',
                id_proof_number='AB-1234567'
            WHERE organization_id='org-a' AND principal_id='person-a'
        """))

    runner.migrate_profile_pii(postgres_engine)

    from firebase_authz.profile_crypto import (
        protect_profile_value,
        reveal_profile_value,
    )
    from sqlalchemy import inspect

    columns = {
        item["name"]
        for item in inspect(postgres_engine).get_columns("organization_member_profiles")
    }
    assert "phone_e164" not in columns
    assert "id_proof_number" not in columns

    with postgres_engine.connect() as conn:
        profile = conn.execute(text("""
            SELECT phone_ciphertext, phone_salt, phone_hmac,
                   id_proof_ciphertext, id_proof_salt, id_proof_hmac,
                   id_proof_fingerprint, id_proof_type
            FROM organization_member_profiles
            WHERE organization_id='org-a' AND principal_id='person-a'
        """)).mappings().one()

    assert profile["phone_ciphertext"] is not None
    assert profile["id_proof_ciphertext"] is not None
    assert profile["phone_salt"] != profile["id_proof_salt"]
    assert reveal_profile_value(
        profile["phone_ciphertext"], profile["phone_salt"], profile["phone_hmac"],
        "phone", "org-a", "person-a",
    ) == "+919876543210"
    assert reveal_profile_value(
        profile["id_proof_ciphertext"], profile["id_proof_salt"], profile["id_proof_hmac"],
        "id_proof", "org-a", "person-a",
    ) == "AB-1234567"
    assert profile["id_proof_type"] == "passport"

    phone_data = protect_profile_value(
        "+919876543211", "phone", "org-a", "person-b"
    )
    proof_data = protect_profile_value(
        "AB1234567", "id_proof", "org-a", "person-b",
        country_code="IN", id_proof_type="passport",
    )
    assert proof_data["salt"] != profile["id_proof_salt"]
    assert proof_data["fingerprint"] == profile["id_proof_fingerprint"]

    with pytest.raises(IntegrityError):
        with postgres_engine.begin() as conn:
            conn.execute(text("""
                INSERT INTO organization_member_profiles
                    (organization_id, principal_id, full_name, email, country, country_code,
                     id_proof_type, phone_ciphertext, phone_salt, phone_hmac,
                     id_proof_ciphertext, id_proof_salt, id_proof_hmac,
                     id_proof_fingerprint, id_proof_provided_at)
                VALUES
                    ('org-a', 'person-b', 'Second Person', 'second@example.com',
                     'India', 'IN', 'passport', :phone_ciphertext, :phone_salt, :phone_hmac,
                     :id_ciphertext, :id_salt, :id_hmac, :fingerprint, now())
            """), {
                "phone_ciphertext": phone_data["ciphertext"],
                "phone_salt": phone_data["salt"],
                "phone_hmac": phone_data["hmac"],
                "id_ciphertext": proof_data["ciphertext"],
                "id_salt": proof_data["salt"],
                "id_hmac": proof_data["hmac"],
                "fingerprint": proof_data["fingerprint"],
            })


def test_diagnostic_session_claim_and_scope_isolation_on_disposable_postgres(
    postgres_engine, monkeypatch
):
    monkeypatch.setattr(runner, "connect", lambda: postgres_engine)
    runner.run_migrations()
    claim_hash = "a" * 64
    with postgres_engine.begin() as conn:
        conn.execute(text("INSERT INTO principals(principal_id) VALUES ('diag-a'),('diag-b')"))
        conn.execute(text("INSERT INTO organizations(organization_id,name,created_by_principal_id) VALUES ('diag-org-a','A','diag-a'),('diag-org-b','B','diag-b')"))
        conn.execute(text("INSERT INTO workspaces(workspace_id,organization_id) VALUES ('diag-ws-a','diag-org-a'),('diag-ws-b','diag-org-b')"))
        conn.execute(text("""INSERT INTO organization_members(organization_id,workspace_id,principal_id,employee_id)
            VALUES ('diag-org-a','diag-ws-a','diag-a','DA'),('diag-org-b','diag-ws-b','diag-b','DB')"""))
        conn.execute(text("INSERT INTO diagnostic_sessions(session_id,claim_token_hash,expires_at) VALUES ('diag-session',:hash,now()+interval '15 minutes')"), {"hash": claim_hash})
        conn.execute(text("""INSERT INTO diagnostic_events(event_id,session_id,correlation_id,category,status,payload)
            VALUES ('diag-event','diag-session','corr-a','auth_stage','ok','{}')"""))
        assert conn.execute(text("SELECT claim_token_hash IS NOT NULL FROM diagnostic_sessions WHERE session_id='diag-session'")).scalar_one() is True
        assert conn.execute(text("SELECT count(*) FROM diagnostic_events WHERE organization_id='diag-org-b'")).scalar_one() == 0
        conn.execute(text("""UPDATE diagnostic_sessions SET user_principal_id='diag-a',organization_id='diag-org-a',claimed_at=now(),claim_token_hash=NULL
            WHERE session_id='diag-session' AND claim_token_hash=:hash AND claimed_at IS NULL AND expires_at>now()"""), {"hash": claim_hash})
        conn.execute(text("UPDATE diagnostic_events SET organization_id='diag-org-a',user_principal_id='diag-a' WHERE session_id='diag-session' AND organization_id IS NULL"))
        assert conn.execute(text("SELECT claim_token_hash IS NULL FROM diagnostic_sessions WHERE session_id='diag-session'")).scalar_one() is True
        second = conn.execute(text("""UPDATE diagnostic_sessions SET claimed_at=now(),claim_token_hash=NULL
            WHERE session_id='diag-session' AND claim_token_hash=:hash AND claimed_at IS NULL"""), {"hash": claim_hash})
        assert second.rowcount == 0
        assert conn.execute(text("SELECT count(*) FROM diagnostic_events WHERE organization_id='diag-org-b'")).scalar_one() == 0
        assert conn.execute(text("SELECT count(*) FROM diagnostic_events WHERE organization_id='diag-org-a'")).scalar_one() == 1
        conn.execute(text("INSERT INTO diagnostic_sessions(session_id,claim_token_hash,expires_at) VALUES ('expired-session',:hash,now()-interval '1 minute')"), {"hash": claim_hash})
        expired = conn.execute(text("""UPDATE diagnostic_sessions SET claimed_at=now(),claim_token_hash=NULL
            WHERE session_id='expired-session' AND claim_token_hash=:hash AND claimed_at IS NULL AND expires_at>now()"""), {"hash": claim_hash})
        assert expired.rowcount == 0


def test_diagnostic_route_functions_use_disposable_postgres_for_claim_and_events(
    postgres_engine, monkeypatch
):
    monkeypatch.setattr(runner, "connect", lambda: postgres_engine)
    runner.run_migrations()
    from sqlalchemy.orm import sessionmaker
    from firebase_authz import admin_diagnostics as diagnostics

    monkeypatch.setattr(diagnostics, "SessionLocal", sessionmaker(bind=postgres_engine, future=True))
    subject = "route-subject"
    with postgres_engine.begin() as conn:
        conn.execute(text("INSERT INTO principals(principal_id) VALUES ('route-principal')"))
        conn.execute(text("INSERT INTO organizations(organization_id,name,created_by_principal_id) VALUES ('route-org','Route','route-principal')"))
        conn.execute(text("INSERT INTO workspaces(workspace_id,organization_id) VALUES ('route-ws','route-org')"))
        conn.execute(text("INSERT INTO organization_members(organization_id,workspace_id,principal_id,employee_id) VALUES ('route-org','route-ws','route-principal','R1')"))
        conn.execute(text("INSERT INTO identity_bindings(provider,provider_subject,principal_id) VALUES ('supabase',:subject,'route-principal')"), {"subject": subject})

    created = diagnostics.create_session()
    item = diagnostics.EventIn(session_id=created["support_reference"], claim_secret=created["claim_secret"], correlation_id="route-correlation", category="office_dialog_open", status="started", payload={"stage": "office_dialog_open"})
    assert diagnostics.anonymous_event(item) == {"accepted": True}
    with pytest.raises(Exception):
        diagnostics.anonymous_event(diagnostics.EventIn(session_id=created["support_reference"], claim_secret=created["claim_secret"], correlation_id="bad", category="stage", status="failed", payload={"access_token": "Bearer eyJsecret"}))
    monkeypatch.setattr(diagnostics, "_claims", lambda _: {"sub": subject, "email_verified": True})
    assert diagnostics.claim_session(diagnostics.SessionClaim(session_id=created["support_reference"], claim_secret=created["claim_secret"]), "Bearer route-token") == {"claimed": True}
    with pytest.raises(Exception):
        diagnostics.claim_session(diagnostics.SessionClaim(session_id=created["support_reference"], claim_secret=created["claim_secret"]), "Bearer route-token")
    with postgres_engine.connect() as conn:
        row = conn.execute(text("SELECT claim_token_hash,organization_id,user_principal_id FROM diagnostic_sessions WHERE session_id=:session"), {"session": created["support_reference"]}).mappings().one()
        assert row["claim_token_hash"] is None
        assert row["organization_id"] == "route-org"
        assert row["user_principal_id"] == "route-principal"
        assert conn.execute(text("SELECT organization_id,user_principal_id FROM diagnostic_events WHERE session_id=:session"), {"session": created["support_reference"]}).one() == ("route-org", "route-principal")

    with pytest.raises(Exception):
        diagnostics.anonymous_event(diagnostics.EventIn(session_id=created["support_reference"], claim_secret="x" * 48, correlation_id="bad", category="stage", status="failed"))


def test_diagnostic_http_endpoints_use_disposable_postgres(
    postgres_engine, monkeypatch
):
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from sqlalchemy.orm import sessionmaker
    from firebase_authz import admin_diagnostics as diagnostics

    monkeypatch.setattr(runner, "connect", lambda: postgres_engine)
    runner.run_migrations()
    monkeypatch.setattr(diagnostics, "SessionLocal", sessionmaker(bind=postgres_engine, future=True))
    with postgres_engine.begin() as conn:
        conn.execute(text("INSERT INTO principals(principal_id) VALUES ('http-principal')"))
        conn.execute(text("INSERT INTO organizations(organization_id,name,created_by_principal_id) VALUES ('http-org','HTTP','http-principal')"))
        conn.execute(text("INSERT INTO workspaces(workspace_id,organization_id) VALUES ('http-ws','http-org')"))
        conn.execute(text("INSERT INTO organization_members(organization_id,workspace_id,principal_id,employee_id) VALUES ('http-org','http-ws','http-principal','H1')"))
        conn.execute(text("INSERT INTO identity_bindings(provider,provider_subject,principal_id) VALUES ('supabase','http-subject','http-principal')"))
    app = FastAPI()
    app.include_router(diagnostics.diagnostic_router)
    with TestClient(app) as client:
        created = client.post("/v1/diagnostics/sessions").raise_for_status().json()
        session_id = created["support_reference"]
        secret = created["claim_secret"]
        event = {"session_id": session_id, "claim_secret": secret, "correlation_id": "http-correlation", "category": "office_dialog_open", "status": "started", "payload": {"stage": "office_dialog_open"}}
        assert client.post("/v1/diagnostics/events", json=event).status_code == 200
        bad = dict(event, claim_secret="x" * 48)
        assert client.post("/v1/diagnostics/events", json=bad).status_code == 403
        sensitive = dict(event, payload={"access_token": "Bearer eyJsecret"})
        assert client.post("/v1/diagnostics/events", json=sensitive).status_code == 422
        monkeypatch.setattr(diagnostics, "_claims", lambda _: {"sub": "http-subject", "email_verified": True})
        headers = {"Authorization": "Bearer test-token"}
        assert client.post("/v1/diagnostics/sessions/claim", json={"session_id": session_id, "claim_secret": secret}, headers=headers).status_code == 200
        assert client.post("/v1/diagnostics/sessions/claim", json={"session_id": session_id, "claim_secret": secret}, headers=headers).status_code == 403


def test_diagnostic_http_claim_is_single_winner_under_concurrency(postgres_engine, monkeypatch):
    from concurrent.futures import ThreadPoolExecutor
    from threading import Barrier
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from sqlalchemy.orm import sessionmaker
    from firebase_authz import admin_diagnostics as diagnostics

    monkeypatch.setattr(runner, "connect", lambda: postgres_engine)
    runner.run_migrations()
    monkeypatch.setattr(diagnostics, "SessionLocal", sessionmaker(bind=postgres_engine, future=True))
    with postgres_engine.begin() as conn:
        conn.execute(text("INSERT INTO principals(principal_id) VALUES ('concurrent-principal')"))
        conn.execute(text("INSERT INTO organizations(organization_id,name,created_by_principal_id) VALUES ('concurrent-org','Concurrent','concurrent-principal')"))
        conn.execute(text("INSERT INTO workspaces(workspace_id,organization_id) VALUES ('concurrent-ws','concurrent-org')"))
        conn.execute(text("INSERT INTO organization_members(organization_id,workspace_id,principal_id,employee_id) VALUES ('concurrent-org','concurrent-ws','concurrent-principal','C1')"))
        conn.execute(text("INSERT INTO identity_bindings(provider,provider_subject,principal_id) VALUES ('supabase','concurrent-subject','concurrent-principal')"))
    app = FastAPI(); app.include_router(diagnostics.diagnostic_router)
    with TestClient(app) as creator:
        created = creator.post("/v1/diagnostics/sessions").raise_for_status().json()
        event = {"session_id": created["support_reference"], "claim_secret": created["claim_secret"], "correlation_id": "concurrent-event", "category": "claim_race", "status": "started", "payload": {"stage": "claim_race"}}
        assert creator.post("/v1/diagnostics/events", json=event).status_code == 200
    payload = {"session_id": created["support_reference"], "claim_secret": created["claim_secret"]}
    auth_ready = Barrier(2)
    def synchronized_claims(_authorization):
        try:
            auth_ready.wait(timeout=10)
        except Exception as exc:
            raise AssertionError("concurrent claim authentication barrier timed out") from exc
        return {"sub": "concurrent-subject", "email_verified": True}
    monkeypatch.setattr(diagnostics, "_claims", synchronized_claims)
    def claim():
        with TestClient(app) as client:
            return client.post("/v1/diagnostics/sessions/claim", json=payload, headers={"Authorization": "Bearer concurrent"}).status_code
    with ThreadPoolExecutor(max_workers=2) as pool:
        statuses = list(pool.map(lambda _: claim(), range(2)))
    assert sorted(statuses) == [200, 403]
    with postgres_engine.connect() as conn:
        row = conn.execute(text("SELECT organization_id,user_principal_id,claimed_at FROM diagnostic_sessions WHERE session_id=:session"), {"session": created["support_reference"]}).mappings().one()
        assert row["organization_id"] == "concurrent-org"
        assert row["user_principal_id"] == "concurrent-principal"
        assert row["claimed_at"] is not None
        event_row = conn.execute(text("SELECT organization_id,user_principal_id,session_id FROM diagnostic_events WHERE session_id=:session AND correlation_id='concurrent-event'"), {"session": created["support_reference"]}).mappings().one()
        assert dict(event_row) == {"organization_id": "concurrent-org", "user_principal_id": "concurrent-principal", "session_id": created["support_reference"]}


CONTROL_TABLES = (
    "identity_bindings",
    "organization_members",
    "member_roles",
    "organizational_assignments",
    "dataset_authorization",
    "resource_grants",
    "working_copy_authorization",
    "working_copy_assignments",
    "manager_dataset_upload_grants",
    "dataset_change_proposals",
)


@pytest.mark.parametrize("client_role", ["anon", "authenticated"])
def test_control_relation_administration_denied(postgres_engine, client_role):
    """Exercise all ten migrated relations in rollback-only savepoints."""
    from sqlalchemy.exc import DBAPIError

    runner.apply_pending(postgres_engine)
    with postgres_engine.begin() as conn:
        for table in CONTROL_TABLES:
            qualified = f"public.{table}"
            first_column = conn.scalar(text(
                "SELECT quote_ident(attname) FROM pg_attribute "
                "WHERE attrelid=to_regclass(:name) AND attnum>0 AND NOT attisdropped "
                "AND attgenerated='' AND attidentity='' ORDER BY attnum LIMIT 1"
            ), {"name": qualified})
            assert first_column
            for operation in (
                f"INSERT INTO {qualified} ({first_column}) SELECT NULL WHERE false",
                f"UPDATE {qualified} SET {first_column}=DEFAULT WHERE false",
                f"DELETE FROM {qualified} WHERE false",
                f"TRUNCATE TABLE {qualified}",
                f"ALTER TABLE {qualified} ADD COLUMN disposable_probe integer",
            ):
                with pytest.raises(DBAPIError) as denied:
                    with conn.begin_nested():
                        conn.exec_driver_sql(f"SET LOCAL ROLE {client_role}")
                        conn.exec_driver_sql(operation)
                assert denied.value.orig.sqlstate == "42501", (client_role, table, operation)
            assert conn.scalar(text(
                "SELECT relrowsecurity FROM pg_class WHERE oid=to_regclass(:name)"
            ), {"name": qualified}), table


@pytest.mark.parametrize("script", [
    MIGRATIONS / "0046_restrict_dataset_control_table_privileges.sql",
    MIGRATIONS.parent / "tools" / "reconcile_0046_forward.sql",
])
def test_dataset_control_table_migration_removes_only_client_truncate(postgres_engine, script):
    runner.apply_pending(postgres_engine)
    tables = CONTROL_TABLES
    migration = script.read_text(encoding="utf-8")
    with postgres_engine.begin() as conn:
        # Rehearse the observed nine-of-ten effective permission pattern.
        exposed = set(tables) - {"manager_dataset_upload_grants"}
        for name in sorted(exposed):
            conn.exec_driver_sql(f"GRANT TRUNCATE ON public.{name} TO anon, authenticated")

        def check_effective(expected):
            for role in ("anon", "authenticated"):
                actual = set(conn.scalars(text("""
                    SELECT relname FROM pg_class
                    WHERE relnamespace='public'::regnamespace AND relname=ANY(:names)
                      AND has_table_privilege(:role, oid, 'TRUNCATE')
                """), {"names": list(tables), "role": role}))
                assert actual == expected

        check_effective(exposed)
        rehearsal = conn.begin_nested()
        conn.exec_driver_sql(migration)
        check_effective(set())
        conn.exec_driver_sql(migration)
        check_effective(set())
        rehearsal.rollback()
        check_effective(exposed)

        # Recreate broad historical grants on these disposable, migrated tables.
        for name in tables:
            conn.exec_driver_sql(f"GRANT TRUNCATE ON public.{name} TO PUBLIC, anon, authenticated, service_role")
            conn.exec_driver_sql(f"GRANT SELECT ON public.{name} TO authenticated")
        conn.exec_driver_sql(migration)
        conn.exec_driver_sql(migration)
        for name in tables:
            row = conn.execute(text("""
                SELECT has_table_privilege('anon', :target, 'TRUNCATE'),
                       has_table_privilege('authenticated', :target, 'TRUNCATE'),
                       has_table_privilege('service_role', :target, 'TRUNCATE'),
                       has_table_privilege('authenticated', :target, 'SELECT')
            """), {"target": f"public.{name}"}).one()
            assert tuple(row) == (False, False, True, True), name


def test_invitation_swipes(postgres_engine, monkeypatch):
    from sqlalchemy.orm import sessionmaker
    from firebase_authz import supabase_provider as provider

    monkeypatch.setattr(runner, "connect", lambda: postgres_engine)
    runner.run_migrations()
    _seed_manager_assignments(postgres_engine)
    monkeypatch.setattr(provider, "SessionLocal", sessionmaker(bind=postgres_engine))
    sent = []
    monkeypatch.setattr(provider, "_resend_invitation", lambda row: sent.append(row["email"]))
    with postgres_engine.begin() as conn:
        conn.execute(text("""INSERT INTO identity_bindings(provider, provider_subject, principal_id)
            VALUES ('supabase','head','person-a'), ('supabase','manager','person-b')"""))
        conn.execute(text("""INSERT INTO member_roles(organization_id, principal_id, role_id)
            VALUES ('org-a','person-a','branch_head'), ('org-a','person-b','manager')"""))
        conn.execute(text("UPDATE organizational_assignments SET role_id='branch_head' WHERE principal_id='person-a'"))
        conn.execute(text("""INSERT INTO locations(location_id, organization_id, name, branch_identifier)
            VALUES ('branch-b','org-a','Branch B','BRANCH-B')"""))
        conn.execute(text("""INSERT INTO invitations
            (invitation_id,organization_id,email,employee_id,role_id,location_id,expires_at)
            VALUES ('here','org-a','a@example.test','EMP-C','manager','branch-a',NULL),
                   ('away','org-a','b@example.test','EMP-D','manager','branch-b',NULL),
                   ('old','org-a','c@example.test','EMP-E','manager','branch-a',now()-interval '1 day')"""))

    def act(target, revoke, user="head"):
        return provider.manage_invitation({"provider":"supabase", "sub":user}, "org-a", target, revoke=revoke)

    for revoke in (True, False):
        for target in ("old", "away"):
            with pytest.raises(provider.AuthzError):
                act(target, revoke)
        with pytest.raises(provider.AuthzError):
            act("here", revoke, "manager")
    assert act("here", False)["status"] == "sent"
    with pytest.raises(provider.InvitationCooldown):
        act("here", False)
    assert act("here", True)["status"] == "revoked"
    with pytest.raises(provider.AuthzError):
        act("here", False)
    assert sent == ["a@example.test"]


def test_copy_delegation_requires_live_issuer_and_recipient_scope(postgres_engine):
    from firebase_authz import supabase_provider as provider
    from firebase_authz.management_domain import _permissions

    runner.apply_pending(postgres_engine)
    _seed_manager_assignments(postgres_engine)
    with postgres_engine.begin() as db:
        db.execute(text("""
            INSERT INTO sections(section_id,organization_id,location_id,name)
            VALUES ('team-a','org-a','branch-a','A'), ('team-b','org-a','branch-a','B');
            INSERT INTO member_roles(organization_id,principal_id,role_id)
            VALUES ('org-a','person-a','branch_head'), ('org-a','person-b','team_lead');
            UPDATE organizational_assignments SET role_id='branch_head' WHERE assignment_id='assignment-a';
            UPDATE organizational_assignments SET role_id='team_lead',section_id='team-a'
            WHERE assignment_id='assignment-b';
            INSERT INTO authorization_resources(organization_id,resource_id,resource_type,owner_principal_id)
            VALUES ('org-a','dataset-a','dataset','person-a');
            INSERT INTO dataset_authorization(organization_id,dataset_id,owner_principal_id,location_id)
            VALUES ('org-a','dataset-a','person-a','branch-a');
            INSERT INTO identity_bindings(provider,provider_subject,principal_id)
            VALUES ('supabase','person-a','person-a');
            INSERT INTO delegations(delegation_id,organization_id,workspace_id,team_lead_principal_id,
                issuer_principal_id,issuer_assignment_id,lead_assignment_id,scope_location_id,scope_section_id,dataset_ids,permissions)
            VALUES ('d','org-a','workspace-a','person-b','person-a','assignment-a','assignment-b','branch-a','team-a',
                    '["dataset-a"]','["dataset.create_working_copy"]');
        """))
        for role in ("anon", "authenticated"):
            assert not db.execute(text("""
                SELECT has_table_privilege(:role, 'delegations', 'SELECT,INSERT,UPDATE,DELETE,TRUNCATE')
            """), {"role": role}).scalar_one()
        assert db.execute(text("SELECT relrowsecurity FROM pg_class WHERE oid='delegations'::regclass")).scalar_one()

        # Simulate a second permissive bucket policy in the disposable fixture.
        db.execute(text("""
            INSERT INTO storage.objects(bucket_id, name) VALUES ('managed-datasets','a'), ('other','b');
            CREATE POLICY test_other_buckets ON storage.objects FOR SELECT TO authenticated USING (true);
            SET LOCAL ROLE authenticated;
        """))
        assert db.execute(text("SELECT bucket_id FROM storage.objects")).scalars().all() == ["other"]
        db.execute(text("RESET ROLE"))

        def allowed(org="org-a", workspace="workspace-a", dataset="dataset-a"):
            return provider._active_copy_delegation(db, org, workspace, "person-b", dataset)

        assert allowed()
        assert not allowed(org="other")
        assert not allowed(workspace="other")
        assert not allowed(dataset="other")
        for change in (
            "UPDATE delegations SET status='revoked'",
            "UPDATE delegations SET expires_at=now()",
            "UPDATE delegations SET issuer_assignment_id=NULL",
            "UPDATE identity_bindings SET status='inactive'",
            "DELETE FROM role_permissions WHERE permission_id='delegation.manage'",
            "UPDATE organization_members SET status='suspended' WHERE principal_id='person-a'",
            "UPDATE organization_members SET status='suspended' WHERE principal_id='person-b'",
            "UPDATE organizational_assignments SET section_id='team-b' WHERE role_id='team_lead'",
            "UPDATE organizational_assignments SET status='inactive' WHERE role_id='branch_head'",
            "UPDATE dataset_authorization SET location_id=NULL",
            "DELETE FROM member_roles WHERE role_id='branch_head'",
        ):
            savepoint = db.begin_nested()
            db.execute(text(change))
            assert not allowed(), change
            savepoint.rollback()

        db.execute(text("""
            UPDATE organizational_assignments SET role_id='manager' WHERE assignment_id='assignment-a';
            INSERT INTO member_roles(organization_id,principal_id,role_id) VALUES ('org-a','person-a','manager');
            INSERT INTO role_permissions(role_id,permission_id) VALUES ('manager','users.manage')
            ON CONFLICT DO NOTHING;
        """))
        permissions = _permissions(db, 'org-a', 'person-a')
        assert 'users.manage' not in permissions
        assert 'team_lead.request' in permissions


def test_management_api_uses_current_scope_and_expiring_shares(postgres_engine, monkeypatch):
    import time
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from sqlalchemy.orm import sessionmaker
    from firebase_authz import routes, supabase_provider as provider, management_domain

    runner.apply_pending(postgres_engine)
    _seed_manager_assignments(postgres_engine)
    sessions = sessionmaker(bind=postgres_engine)
    monkeypatch.setattr(provider, "SessionLocal", sessions)
    monkeypatch.setattr(management_domain, "SessionLocal", sessions)
    monkeypatch.setenv("AUTHN_PROVIDER_MODE", "supabase")
    monkeypatch.setenv("AUTHZ_PERSISTENCE_PROVIDER", "supabase")

    def claims(subject):
        return {"provider": "supabase", "uid": subject, "sub": subject, "email_verified": True}

    monkeypatch.setattr(routes, "verify_id_token", claims)
    app = FastAPI()
    app.include_router(routes.router)
    client = TestClient(app)
    headers = {"Authorization": "Bearer person-a", "X-InsightFlow-Workspace-ID": "workspace-a"}
    with postgres_engine.begin() as db:
        db.execute(text("""
            INSERT INTO identity_bindings(provider,provider_subject,principal_id)
            VALUES ('supabase','person-a','person-a'), ('supabase','person-b','person-b');
            INSERT INTO member_roles(organization_id,principal_id,role_id)
            VALUES ('org-a','person-a','manager'), ('org-a','person-b','external_viewer');
            UPDATE organizational_assignments SET role_id='external_viewer' WHERE assignment_id='assignment-b';
            INSERT INTO authorization_resources(organization_id,resource_id,resource_type,owner_principal_id)
            VALUES ('org-a','dataset-a','dataset','person-a');
            INSERT INTO dataset_authorization(organization_id,dataset_id,owner_principal_id,location_id)
            VALUES ('org-a','dataset-a','person-a','branch-a');
        """))
    root = "/v1/authz"
    status = {"workspace_id": "workspace-a", "target_uid": "person-b", "status": "suspended"}
    assert client.post(root + "/membership/status", json=status).status_code == 401
    assert client.post(root + "/membership/status", json=status, headers=headers).status_code == 403
    approve = {"workspace_id": "workspace-a", "target_uid": "person-b", "employee_id": "EMP-B"}
    assert client.post(root + "/approved-employees", json=approve, headers=headers).status_code == 403

    with postgres_engine.begin() as db:
        db.execute(text("""
            UPDATE organizational_assignments SET role_id='branch_head' WHERE assignment_id='assignment-a';
            UPDATE member_roles SET role_id='branch_head' WHERE principal_id='person-a';
            INSERT INTO locations(location_id,organization_id,name,branch_identifier)
            VALUES ('branch-b','org-a','Branch B','BRANCH-B');
            INSERT INTO delegations(delegation_id,organization_id,workspace_id,scope_location_id,team_lead_principal_id)
            VALUES ('other','org-a','workspace-a','branch-b','person-b');
        """))
    snapshot = client.get(root + "/management", headers=headers)
    assert snapshot.status_code == 200
    assert snapshot.json()["delegations"] == []
    assert management_domain.management_overview(claims("person-a"), "workspace-a")["actor"]["role_id"] == "branch_head"

    viewer = claims("person-b")
    def view():
        return provider.authorize_dataset(viewer, "workspace-a", "dataset-a", "dataset.view_original")

    with pytest.raises(provider.AuthzError):
        view()
    grant = {"workspace_id": "workspace-a", "resource_id": "dataset-a", "target_uid": "person-b",
             "permissions": ["dataset.view_original"], "expires_at": int(time.time()*1000)+60000}
    assert client.post(root + "/resource-grants", json=grant, headers=headers).status_code == 200
    assert view()["authorized"]
    with postgres_engine.begin() as db:
        db.execute(text("UPDATE resource_grants SET expires_at=now()"))
    with pytest.raises(provider.AuthzError):
        view()
    assert client.post(root + "/resource-grants", json=grant, headers=headers).status_code == 200
    assert client.post(root + "/resource-grants", json={**grant, "permissions": [], "expires_at": None},
                       headers=headers).status_code == 200
    with pytest.raises(provider.AuthzError):
        view()
    assert client.post(root + "/resource-grants", json=grant, headers=headers).status_code == 200
    with postgres_engine.begin() as db:
        db.execute(text("UPDATE organizational_assignments SET location_id='branch-b' WHERE principal_id='person-b'"))
    assert client.post(root + "/approved-employees", json=approve, headers=headers).status_code == 403
    assert client.post(root + "/membership/status", json=status, headers=headers).status_code == 403
    with postgres_engine.begin() as db:
        db.execute(text("UPDATE organizational_assignments SET location_id='branch-a' WHERE principal_id='person-b'"))
    assert client.post(root + "/membership/status", json=status, headers=headers).status_code == 200
    with postgres_engine.connect() as db:
        events = db.execute(text("""SELECT organization_id, actor_principal_id, metadata
            FROM audit_events WHERE action='membership.status' AND outcome='succeeded'""")).all()
        assert events == [("org-a", "person-a", {"workspace_id": "workspace-a",
                          "target_principal_id": "person-b", "status": "suspended"})]
    with pytest.raises(provider.AuthzError):
        view()

    with postgres_engine.begin() as db:
        db.execute(text("""
            INSERT INTO sections(section_id,organization_id,location_id,name)
            VALUES ('team-a','org-a','branch-a','A');
            UPDATE organization_members SET status='active' WHERE principal_id='person-b';
            UPDATE member_roles SET role_id='team_lead' WHERE principal_id='person-b';
            UPDATE organizational_assignments SET role_id='team_lead', section_id='team-a'
              WHERE principal_id='person-b';
        """))
    delegate = {"workspace_id": "workspace-a", "team_lead_uid": "person-b", "member_ids": [],
                "dataset_ids": ["dataset-a"], "permissions": ["dataset.create_working_copy"]}
    assert client.post(root + "/delegations", json={**delegate, "section_id": "other"},
                       headers=headers).status_code == 403
    result = client.post(root + "/delegations", json=delegate, headers=headers)
    assert result.status_code == 200
    assert provider.authorize_dataset(viewer, "workspace-a", "dataset-a", "dataset.create_working_copy")["authorized"]
    assert client.post(root + "/delegations", json=delegate,
                       headers={"Authorization": "Bearer person-b"}).status_code == 403
    with postgres_engine.begin() as db:
        db.execute(text("UPDATE delegations SET status='revoked' WHERE delegation_id=:id"),
                   {"id": result.json()["delegation_id"]})
    with pytest.raises(provider.AuthzError):
        provider.authorize_dataset(viewer, "workspace-a", "dataset-a", "dataset.create_working_copy")


def test_privilege_reconciliation_and_future_defaults(postgres_engine):
    engine = postgres_engine
    with engine.begin() as conn:
        conn.execute(text("ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON TABLES TO anon, authenticated, service_role"))
        conn.execute(text("ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT ALL ON SEQUENCES TO anon, authenticated"))
    runner.apply_pending(engine)
    with engine.begin() as conn:
        # Simulate the separate ledgers, preserving all existing objects.
        conn.execute(text("DELETE FROM public.insightflow_schema_migrations WHERE left(version,4) BETWEEN '0042' AND '0047' OR left(version,4)='0050'"))
        conn.execute(text("GRANT TRUNCATE ON public.roles, public.member_roles TO anon, authenticated, service_role"))
        conn.execute(text("GRANT TRUNCATE ON public.audit_events TO PUBLIC"))
        conn.execute(text("CREATE TABLE IF NOT EXISTS public.query_history (id bigserial PRIMARY KEY)"))
        conn.execute(text("GRANT ALL ON ALL SEQUENCES IN SCHEMA public TO anon, authenticated"))
        before = conn.scalar(text("SELECT 'public.diagnostic_sessions'::regclass::oid"))
        assert conn.scalar(text("SELECT has_table_privilege('anon','public.roles','TRUNCATE')"))
    applied, _ = runner.apply_pending(engine)
    assert [v[:4] for v in applied] == ["0042","0043","0044","0045","0046","0047","0050"]
    assert runner.apply_pending(engine)[0] == []
    with engine.begin() as conn:
        assert conn.scalar(text("SELECT 'public.diagnostic_sessions'::regclass::oid")) == before
        conn.execute(text("CREATE TABLE public.future_test (id bigserial PRIMARY KEY)"))
        for role in ("anon", "authenticated", "service_role"):
            assert not conn.scalar(text("""
                SELECT count(*) FROM pg_class
                WHERE relnamespace='public'::regnamespace AND relkind IN ('r','p')
                  AND has_table_privilege(:role,oid,'TRUNCATE, TRIGGER, REFERENCES')
            """), {"role":role})
        for role in ("anon","authenticated"):
            assert not conn.scalar(text("""
                SELECT count(*) FROM pg_class
                WHERE relnamespace='public'::regnamespace AND relkind='S'
                  AND CASE WHEN relkind='S' THEN has_sequence_privilege(:role,oid,'SELECT, USAGE, UPDATE') ELSE false END
            """), {"role":role})
            assert not conn.scalar(text("""
                SELECT count(*) FROM pg_proc WHERE pronamespace='public'::regnamespace
                AND prosecdef AND has_function_privilege(:role,oid,'EXECUTE')
            """), {"role":role})
        assert conn.scalar(text("SELECT has_table_privilege('authenticated','public.datasets','SELECT')"))
        assert conn.scalar(text("SELECT has_table_privilege('service_role','public.roles','SELECT')"))


def test_current_membership_on_invitation_execution(postgres_engine, monkeypatch):
    """Exercise actual JWT verification with local keys, never a production session."""
    import time
    from types import SimpleNamespace
    from uuid import uuid4

    import jwt
    from cryptography.hazmat.primitives.asymmetric import ec
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from sqlalchemy.orm import sessionmaker

    from firebase_authz import routes, supabase_auth, supabase_provider as provider

    runner.apply_pending(postgres_engine)
    _seed_manager_assignments(postgres_engine)
    monkeypatch.setattr(provider, "SessionLocal", sessionmaker(bind=postgres_engine))
    monkeypatch.setenv("AUTHN_PROVIDER_MODE", "supabase")
    monkeypatch.setenv("AUTHZ_PERSISTENCE_PROVIDER", "supabase")
    monkeypatch.setenv("SUPABASE_URL", "https://fixture.invalid")
    monkeypatch.setenv("SUPABASE_AUTH_ISSUER", "https://fixture.invalid/auth/v1")
    monkeypatch.setenv("SUPABASE_AUTH_AUDIENCE", "authenticated")
    key = ec.generate_private_key(ec.SECP256R1())
    jwks = SimpleNamespace(get_signing_key_from_jwt=lambda _: SimpleNamespace(key=key.public_key()))
    monkeypatch.setattr(supabase_auth, "_jwks_client", lambda _: jwks)
    monkeypatch.setattr(supabase_auth, "_fetch_supabase_user", lambda token, subject: {
        "id": subject, "email_confirmed_at": "2026-01-01T00:00:00Z",
    })
    app = FastAPI()
    app.include_router(routes.router)
    client = TestClient(app)
    session = str(uuid4())

    def issue():
        now = int(time.time())
        return jwt.encode({
            "sub": "head", "session_id": session, "jti": str(uuid4()), "iat": now,
            "exp": now + 600, "iss": "https://fixture.invalid/auth/v1",
            "aud": "authenticated", "role": "authenticated",
        }, key, algorithm="ES256")

    def revoke(token):
        return client.post("/v1/authz/invitations/revoke",
                           json={"workspace_id": "org-a", "invitation_id": "pending"},
                           headers={"Authorization": "Bearer " + token}).status_code

    def change(sql):
        with postgres_engine.begin() as db:
            db.execute(text(sql))

    change("""
        INSERT INTO identity_bindings(provider,provider_subject,principal_id)
            VALUES ('supabase','head','person-a');
        INSERT INTO member_roles(organization_id,principal_id,role_id)
            VALUES ('org-a','person-a','branch_head');
        UPDATE organizational_assignments SET role_id='branch_head' WHERE assignment_id='assignment-a';
        INSERT INTO locations(location_id,organization_id,name,branch_identifier)
            VALUES ('branch-b','org-a','Branch B','BRANCH-B');
        INSERT INTO invitations(invitation_id,organization_id,email,employee_id,role_id,location_id)
            VALUES ('pending','org-a','pending@example.test','EMP-C','manager','branch-a');
    """)
    current = issue()
    changes = [
        ("organization_members", "status='suspended'", "status='active'"),
        ("organization_members", "status='removed'", "status='active'"),
        ("organization_members", "status='revoked'", "status='active'"),
        ("organizational_assignments", "status='inactive'", "status='active'"),
        ("organizational_assignments", "location_id='branch-b'", "location_id='branch-a'"),
        ("member_roles", "role_id='manager'", "role_id='branch_head'"),
        ("identity_bindings", "status='inactive'", "status='active'"),
    ]
    for table, disable, restore in changes:
        change(f"UPDATE {table} SET {disable} WHERE principal_id='person-a'")
        assert revoke(current) == 403, (table, disable)
        assert revoke(issue()) == 403, (table, disable)
        change(f"UPDATE {table} SET {restore} WHERE principal_id='person-a'")
    with postgres_engine.connect() as db:
        assert db.scalar(text("SELECT status FROM invitations WHERE invitation_id='pending'")) == "invited"
        assert db.scalar(text("SELECT count(*) FROM audit_events WHERE action='invitation.revoke'")) == 0
    assert revoke(current) == 200
    assert revoke(issue()) == 403
    with postgres_engine.connect() as db:
        assert db.scalar(text("SELECT status FROM invitations WHERE invitation_id='pending'")) == "revoked"
        assert db.scalar(text("""SELECT count(*) FROM audit_events WHERE action='invitation.revoke'
            AND actor_principal_id='person-a' AND organization_id='org-a' AND outcome='succeeded'""")) == 1


def test_direct_reapplication_preserves_scope_and_role_privileges(postgres_engine):
    engine = postgres_engine
    runner.apply_pending(engine)
    _seed_manager_assignments(engine)
    with engine.begin() as db:
        db.execute(text("GRANT SELECT, INSERT, UPDATE, DELETE ON public.locations TO service_role"))
        db.execute(text("CREATE TABLE IF NOT EXISTS public.query_history (id bigserial PRIMARY KEY)"))
        db.execute(text("GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO service_role"))
        db.execute(text("GRANT TRUNCATE ON public.locations TO PUBLIC,service_role"))
        for _ in range(2):
            for version in ("0049", "0050"):
                db.exec_driver_sql(next(p for p in runner.migration_files()
                                        if p.stem.startswith(version)).read_text(encoding="utf-8"))
            assert db.scalar(text("SELECT count(*) FROM public.locations WHERE location_id='branch-a'")) == 1
            for privilege in ("SELECT", "INSERT", "UPDATE", "DELETE"):
                assert db.scalar(text("SELECT has_table_privilege('service_role','public.locations',:p)"),
                                 {"p": privilege})
            assert not db.scalar(text("""SELECT has_table_privilege('service_role','public.locations','TRUNCATE')
                OR has_table_privilege('anon','public.locations','TRUNCATE')"""))
            assert db.scalar(text("""SELECT count(*) FROM pg_policies
                WHERE (schemaname,tablename,policyname) IN
                (('public','resource_grants','current_resource_grant'),
                 ('storage','objects','managed_archive_backend_only'))
                AND permissive='RESTRICTIVE'""")) == 2
            assert db.scalar(text("""SELECT has_sequence_privilege('service_role',
                pg_get_serial_sequence('public.query_history','id'),'USAGE')"""))


def test_inherited_privilege_aborts_without_changing_parent_role(postgres_engine):
    from sqlalchemy.exc import DBAPIError

    runner.apply_pending(postgres_engine)
    sql = next(p for p in runner.migration_files() if p.stem.startswith("0050")).read_text(encoding="utf-8")
    # All role changes are transaction-local to this disposable cluster.
    with postgres_engine.connect() as db:
        with db.begin() as transaction:
            db.execute(text("CREATE ROLE fixture_parent_412 NOLOGIN"))
            db.execute(text("GRANT fixture_parent_412 TO authenticated"))
            db.execute(text("GRANT TRUNCATE ON public.locations TO fixture_parent_412"))
            with pytest.raises(DBAPIError, match="Review inherited administrative privileges"):
                with db.begin_nested():
                    db.exec_driver_sql(sql)
            assert db.scalar(text("SELECT has_table_privilege('fixture_parent_412','public.locations','TRUNCATE')"))
            transaction.rollback()


def test_invitation_role_and_organization_boundaries(postgres_engine, monkeypatch):
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from sqlalchemy.orm import sessionmaker
    from firebase_authz import routes, supabase_provider as provider

    runner.apply_pending(postgres_engine)
    _seed_manager_assignments(postgres_engine)
    monkeypatch.setattr(provider, "SessionLocal", sessionmaker(bind=postgres_engine))
    monkeypatch.setenv("AUTHN_PROVIDER_MODE", "supabase")
    monkeypatch.setenv("AUTHZ_PERSISTENCE_PROVIDER", "supabase")
    monkeypatch.setattr(routes, "verify_id_token", lambda uid: {
        "provider": "supabase", "sub": uid, "uid": uid, "email_verified": True,
    })
    app = FastAPI()
    app.include_router(routes.router)
    client = TestClient(app)
    with postgres_engine.begin() as db:
        db.execute(text("""
            INSERT INTO identity_bindings(provider,provider_subject,principal_id)
              VALUES ('supabase','actor','person-a');
            INSERT INTO sections(section_id,organization_id,location_id,name)
              VALUES ('section-a','org-a','branch-a','A');
            INSERT INTO organizations(organization_id,name,created_by_principal_id)
              VALUES ('org-b','Second','person-b');
            INSERT INTO locations(location_id,organization_id,name,branch_identifier)
              VALUES ('branch-b','org-b','Second','SECOND-B');
            INSERT INTO invitations(invitation_id,organization_id,email,employee_id,role_id,location_id)
              VALUES ('same','org-a','first@example.test','EMP-X','manager','branch-a'),
                     ('other','org-b','second@example.test','EMP-Y','manager','branch-b');
        """))

    def revoke(org, invite, authenticated=True):
        return client.post("/v1/authz/invitations/revoke",
                           headers={"Authorization": "Bearer actor"} if authenticated else {},
                           json={"workspace_id": org, "invitation_id": invite}).status_code

    assert revoke("org-a", "same", False) == 401
    for role in ("manager", "team_lead", "data_analyst", "data_engineer", "business_analyst",
                 "external_viewer", "organization_owner"):
        with postgres_engine.begin() as db:
            db.execute(text("DELETE FROM member_roles WHERE principal_id='person-a'"))
            db.execute(text("""INSERT INTO member_roles(organization_id,principal_id,role_id)
                VALUES ('org-a','person-a',:role)"""), {"role": role})
            db.execute(text("""UPDATE organizational_assignments SET role_id=:role,
                section_id=CASE WHEN :role='team_lead' THEN 'section-a' ELSE NULL END,
                location_id=CASE WHEN :role='organization_owner' THEN NULL ELSE 'branch-a' END
                WHERE assignment_id='assignment-a'"""), {"role": role})
        assert revoke("org-b", "other") == 403
        assert revoke("org-a", "other") == 403
        assert revoke("org-a", "same") == (200 if role == "organization_owner" else 403)
    with postgres_engine.connect() as db:
        assert db.scalar(text("SELECT status FROM invitations WHERE invitation_id='other'")) == "invited"
        assert db.scalar(text("SELECT count(*) FROM audit_events WHERE action='invitation.revoke'")) == 1


def test_revocation_and_membership_rollback_on_audit_failure(postgres_engine, monkeypatch):
    """Both writes must roll back if the success record cannot commit."""
    from sqlalchemy.exc import IntegrityError
    from sqlalchemy.orm import sessionmaker
    from firebase_authz import supabase_provider as provider

    runner.apply_pending(postgres_engine)
    _seed_manager_assignments(postgres_engine)
    monkeypatch.setattr(provider, "SessionLocal", sessionmaker(bind=postgres_engine))
    with postgres_engine.begin() as db:
        db.execute(text("""
            INSERT INTO identity_bindings(provider, provider_subject, principal_id)
            VALUES ('supabase','head','person-a'), ('supabase','member','person-b');
            INSERT INTO member_roles(organization_id,principal_id,role_id)
            VALUES ('org-a','person-a','branch_head'), ('org-a','person-b','manager');
            UPDATE organizational_assignments SET role_id='branch_head' WHERE assignment_id='assignment-a';
            INSERT INTO invitations(invitation_id,organization_id,email,employee_id,role_id,location_id)
            VALUES ('pending','org-a','pending@example.test','EMP-C','manager','branch-a');
            ALTER TABLE audit_events ADD CONSTRAINT fixture_reject_event
            CHECK (action NOT IN ('membership.status','invitation.revoke'));
        """))
    claims = {"provider": "supabase", "uid": "head", "sub": "head", "email_verified": True}
    with pytest.raises(IntegrityError, match="fixture_reject_event"):
        provider.set_membership_status(claims, "workspace-a", "member", "suspended")
    with pytest.raises(IntegrityError, match="fixture_reject_event"):
        provider.manage_invitation(claims, "org-a", "pending", revoke=True)
    with postgres_engine.connect() as db:
        assert db.scalar(text("SELECT status FROM organization_members WHERE principal_id='person-b'")) == "active"
        assert db.scalar(text("SELECT status FROM invitations WHERE invitation_id='pending'")) == "invited"
        assert db.scalar(text("SELECT count(*) FROM audit_events")) == 0


def test_directory_http_role_transitions_and_scope(postgres_engine, monkeypatch):
    """Keep one identity while the database changes role, branch and membership."""
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from sqlalchemy.orm import sessionmaker
    from firebase_authz import management_domain, management_routes

    runner.apply_pending(postgres_engine)
    _seed_manager_assignments(postgres_engine)
    monkeypatch.setattr(management_domain, "SessionLocal", sessionmaker(bind=postgres_engine))
    monkeypatch.setenv("AUTHN_PROVIDER_MODE", "supabase")
    monkeypatch.setenv("AUTHZ_PERSISTENCE_PROVIDER", "supabase")

    def verified_subject(token, require_email_verified):
        assert token == "fixture" and require_email_verified
        return {"sub": "actor", "uid": "actor", "email_verified": True, "provider": "supabase"}

    monkeypatch.setattr(management_routes, "verify_supabase_access_token", verified_subject)
    app = FastAPI()
    app.include_router(management_routes.router)
    client = TestClient(app)
    prefix = "/v1/authz/management/"
    headers = {"Authorization": "Bearer fixture", "X-InsightFlow-Workspace-ID": "workspace-a"}

    def execute(sql, **params):
        with postgres_engine.begin() as db:
            db.execute(text(sql), params)

    execute("""
        INSERT INTO identity_bindings(provider,provider_subject,principal_id)
          VALUES ('supabase','actor','person-a');
        INSERT INTO organizations(organization_id,name,created_by_principal_id)
          VALUES ('org-z','Unrelated','person-b');
        INSERT INTO workspaces(workspace_id,organization_id) VALUES ('workspace-z','org-z');
        INSERT INTO locations(location_id,organization_id,name,branch_identifier)
          VALUES ('branch-b','org-a','Branch B','BRANCH-B'),('branch-z','org-z','Unrelated','BRANCH-Z');
        INSERT INTO sections(section_id,organization_id,location_id,name)
          VALUES ('a1','org-a','branch-a','First'), ('a2','org-a','branch-a','Second'),
                 ('b1','org-a','branch-b','Third'), ('z1','org-z','branch-z','Other');
        INSERT INTO member_roles(organization_id,principal_id,role_id)
          VALUES ('org-a','person-a','manager'), ('org-a','person-b','manager');
        UPDATE organizational_assignments SET location_id='branch-b' WHERE assignment_id='assignment-b';
    """)
    execute("""
        INSERT INTO audit_events(event_id,organization_id,actor_principal_id,action,outcome,metadata)
        VALUES ('ea','org-a','person-a','fixture','success','{"location_id":"branch-a"}'),
               ('eb','org-a','person-b','fixture','success','{"location_id":"branch-b"}'),
               ('ez','org-z','person-b','fixture','success','{"location_id":"branch-z"}')
    """)
    routes = ("locations", "sections", "assignments", "people", "audit", "overview")
    for route in routes:
        assert client.get(prefix + route).status_code == 401

    for role, locations, sections in (
        ("organization_owner", {"branch-a", "branch-b"}, {"a1", "a2", "b1"}),
        ("branch_head", {"branch-a"}, {"a1", "a2"}),
        ("manager", {"branch-a"}, {"a1", "a2"}),
        ("team_lead", {"branch-a"}, {"a1"}),
    ):
        execute("UPDATE member_roles SET role_id=:role WHERE principal_id='person-a'", role=role)
        execute("""UPDATE organizational_assignments SET role_id=:role,
            location_id=CASE WHEN :role='organization_owner' THEN NULL ELSE 'branch-a' END,
            section_id=CASE WHEN :role='team_lead' THEN 'a1' ELSE NULL END
            WHERE assignment_id='assignment-a'""", role=role)
        for route, column, expected in (
            ("locations", "location_id", locations),
            ("sections", "section_id", sections),
            ("people", "employee_id", {"EMP-A", "EMP-B"} if role == "organization_owner" else {"EMP-A"}),
            ("assignments", "assignment_id", {"assignment-a", "assignment-b"}
             if role == "organization_owner" else {"assignment-a"}),
        ):
            response = client.get(prefix + route, headers=headers)
            assert response.status_code == 200, (role, route, response.status_code)
            assert {row[column] for row in response.json()[route]} == expected, (role, route)
            foreign = {**headers, "X-InsightFlow-Workspace-ID": "workspace-z"}
            assert client.get(prefix + route, headers=foreign).status_code == 403

        for route in ("overview", "audit"):
            assert client.get(prefix + route, headers=foreign).status_code == 403
        overview = client.get(prefix + "overview", headers=headers)
        assert overview.status_code == 200
        payload = overview.json()
        assert payload["actor"]["role_id"] == role
        assert payload["summary"]["location_count"] == len(locations)
        assert {row["location_id"] for row in payload["locations"]} == locations
        audit = client.get(prefix + "audit", headers=headers)
        if role in {"organization_owner", "branch_head"}:
            assert audit.status_code == 200
            expected_events = {"ea", "eb"} if role == "organization_owner" else {"ea"}
            assert {row["event_id"] for row in audit.json()["audit"]} == expected_events
        else:
            assert audit.status_code == 403

    execute("UPDATE organizational_assignments SET section_id='a2' WHERE assignment_id='assignment-a'")
    assert [s["section_id"] for s in client.get(prefix+"sections", headers=headers).json()["sections"]] == ["a2"]
    for status in ("suspended", "removed", "revoked"):
        execute("UPDATE organization_members SET status=:status WHERE principal_id='person-a'", status=status)
        for route in routes:
            assert client.get(prefix + route, headers=headers).status_code == 403

    def location_state():
        with postgres_engine.connect() as db:
            return (
                dict(db.execute(text("SELECT location_id, name FROM locations")).all()),
                db.scalar(text("SELECT count(*) FROM audit_events")),
            )

    def write(method, suffix, expected_status, context):
        before, events = location_state()
        body = {"name": "Updated " + str(events)}
        if method == "POST":
            body["branch_identifier"] = "BRANCH-NEW"
        response = client.request(method, prefix + "locations" + suffix, headers=context, json=body)
        assert response.status_code == expected_status, (method, suffix, response.status_code)
        after, updated_events = location_state()
        if expected_status == 200:
            expected = {**before, response.json()["location_id"]: body["name"]}
            assert after == expected and updated_events == events + 1
            if suffix:
                assert response.json()["location_id"] == suffix[1:]
            else:
                assert len(after) == len(before) + 1
        else:
            assert (after, updated_events) == (before, events)

    for method, suffix in (("POST", ""), ("PATCH", "/branch-a")):
        write(method, suffix, 401, {})
        write(method, suffix, 403, headers)  # revoked
    execute("UPDATE organization_members SET status='active' WHERE principal_id='person-a'")
    for role in ("data_analyst", "external_viewer", "team_lead", "manager", "branch_head", "organization_owner"):
        execute("""UPDATE organizational_assignments SET role_id=:role,
                     location_id=CASE WHEN :role='organization_owner' THEN NULL ELSE 'branch-a' END,
                     section_id=CASE WHEN :role='team_lead' THEN 'a1' ELSE NULL END
                     WHERE assignment_id='assignment-a';
        """, role=role)
        execute("UPDATE member_roles SET role_id=:role WHERE principal_id='person-a'", role=role)
        write("POST", "", 403, foreign)
        write("PATCH", "/branch-z", 403, headers)
        write("PATCH", "/branch-a", 403, foreign)
        write("PATCH", "/branch-b", 200 if role == "organization_owner" else 403, headers)
        write("PATCH", "/branch-a", 200 if role in {"organization_owner", "branch_head"} else 403, headers)
        write("POST", "", 200 if role == "organization_owner" else 403, headers)


def test_diagnostic_owner_http_scope_and_export(postgres_engine, monkeypatch):
    import csv
    import io
    from fastapi import FastAPI
    from fastapi.testclient import TestClient
    from sqlalchemy.orm import sessionmaker
    from firebase_authz import admin_diagnostics as diagnostics

    runner.apply_pending(postgres_engine)
    _seed_manager_assignments(postgres_engine)
    monkeypatch.setattr(diagnostics, "SessionLocal", sessionmaker(bind=postgres_engine))

    def identity(token, require_email_verified):
        assert require_email_verified and token in {"owner", "manager"}
        return {"sub": token, "email_verified": True}

    monkeypatch.setattr(diagnostics, "verify_supabase_access_token", identity)
    with postgres_engine.begin() as db:
        db.execute(text("""
            ALTER TABLE auth.users ADD COLUMN IF NOT EXISTS email TEXT;
            UPDATE organizational_assignments SET role_id='organization_owner', location_id=NULL
              WHERE assignment_id='assignment-a';
            INSERT INTO member_roles(organization_id,principal_id,role_id)
              VALUES ('org-a','person-a','organization_owner'),('org-a','person-b','manager');
            INSERT INTO identity_bindings(provider,provider_subject,principal_id)
              VALUES ('supabase','owner','person-a'),('supabase','manager','person-b');
            INSERT INTO organizations(organization_id,name,created_by_principal_id)
              VALUES ('org-z','Other','person-b');
            INSERT INTO diagnostic_sessions(session_id,claimed_at,expires_at)
              VALUES ('local',now(),now()+interval '1 hour'),('other',now(),now()+interval '1 hour');
            INSERT INTO diagnostic_events(event_id,session_id,organization_id,user_principal_id,
              branch_id,correlation_id,category,status)
              VALUES ('ea','local','org-a','person-b','branch-a','reference-a','stage','started'),
                     ('ez','other','org-z','person-b','branch-z','reference-z','stage','started');
        """))

    app = FastAPI()
    app.include_router(diagnostics.router)
    client = TestClient(app)
    owner = {"Authorization": "Bearer owner"}
    manager = {"Authorization": "Bearer manager"}
    paths = ("overview", "users", "users/person-b/timeline", "support/search?q=reference",
             "export", "export?format=csv", "audit")

    def records():
        with postgres_engine.connect() as db:
            return tuple(db.execute(text("SELECT * FROM audit_events ORDER BY event_id")).all()), tuple(
                db.execute(text("SELECT * FROM diagnostic_events ORDER BY event_id")).all())

    def denied(path, headers, status):
        before = records()
        response = client.get("/v1/admin/" + path, headers=headers)
        assert response.status_code == status, (path, response.status_code)
        assert records() == before
        assert "reference-a" not in response.text and "reference-z" not in response.text

    for path in paths:
        denied(path, {}, 401)
        denied(path, manager, 403)
        denied(path + ("&" if "?" in path else "?") + "organization_id=org-z", owner, 409)
        response = client.get("/v1/admin/" + path, headers=owner)
        assert response.status_code == 200
        assert "reference-z" not in response.text
        if path == "overview":
            assert response.json() == {"organization_id": "org-a", "total_events": 1, "users": 1}
        elif path == "users":
            assert {r["principal_id"] for r in response.json()["users"]} == {"person-a", "person-b"}
        elif path == "audit":
            assert "diagnostic.report.exported" in {r["action"] for r in response.json()["audit"]}
        else:
            if path == "export?format=csv":
                rows = list(csv.DictReader(io.StringIO(response.text)))
            elif path == "export":
                rows = response.json()
            else:
                rows = response.json()["events" if path.startswith("users/") else "references"]
            assert [row["event_id"] for row in rows] == ["ea"]

    from firebase_authz import company_admin_diagnostics as company
    monkeypatch.setattr(company, "SessionLocal", sessionmaker(bind=postgres_engine))
    app.include_router(company.router)
    internal = ("overview", "users", "users/person-b/timeline", "events/search?q=reference",
                "companies", "backend-requests", "audit")

    def company_audit():
        with postgres_engine.connect() as db:
            return db.execute(text("SELECT * FROM insightflow_company_admin_audit ORDER BY audit_id")).all()

    def company_denials():
        before = records(), company_audit()
        for suffix in internal:
            path = "/v1/company-admin/" + suffix
            assert client.get(path).status_code == 401
            for actor in (owner, manager):
                assert client.get(path, headers=actor).status_code == 403
                assert (records(), company_audit()) == before

    company_denials()
    with postgres_engine.begin() as db:
        db.execute(text("INSERT INTO insightflow_company_admins(principal_id) VALUES ('person-b')"))
    for suffix in internal:
        size = len(company_audit())
        response = client.get("/v1/company-admin/" + suffix, headers=manager)
        assert response.status_code == 200
        data = response.json()
        assert len(company_audit()) == size + 1
        if suffix == "overview":
            assert data["organizations"] == data["total_events"] == 2
        elif suffix == "companies":
            assert {r["organization_id"] for r in data["companies"]} == {"org-a", "org-z"}
        elif suffix == "users":
            assert {r["principal_id"] for r in data["users"]} == {"person-a", "person-b"}
        elif suffix == "backend-requests":
            assert data["requests"] == []
        elif suffix == "audit":
            assert data["audit"]
        else:
            assert {r["event_id"] for r in data["events"]} == {"ea", "ez"}
    with postgres_engine.begin() as db:
        db.execute(text("UPDATE insightflow_company_admins SET active=false, revoked_at=now()"))
    company_denials()

    with postgres_engine.begin() as db:
        db.execute(text("UPDATE organization_members SET status='removed' WHERE principal_id='person-a'"))
    for path in paths:
        denied(path, owner, 409)


@pytest.fixture
def isolated_acl_connection():
    # Keep the shared test database exactly as it was for later integration suites.
    _assert_disposable_test_url(DATABASE_URL)
    engine = create_engine(DATABASE_URL)
    try:
        with engine.connect() as db:
            transaction = db.begin()
            try:
                db.exec_driver_sql("ALTER SCHEMA public RENAME TO preserved_acl_fixture")
                db.exec_driver_sql("CREATE SCHEMA public")
                for role in ("anon", "authenticated", "service_role"):
                    if not db.scalar(text("SELECT 1 FROM pg_roles WHERE rolname=:role"), {"role": role}):
                        db.exec_driver_sql(f"CREATE ROLE {role} NOLOGIN")
                yield db
            finally:
                transaction.rollback()
    finally:
        engine.dispose()


def test_reviewed_browser_acl_roundtrip(isolated_acl_connection):
    """Reconstruct the hosted ACL shape only on disposable relations."""
    from sqlalchemy.exc import DBAPIError

    folder = ROOT / "tools" / "production_review"
    forward = (folder / "browser_acl.sql").read_text(encoding="utf-8")
    rollback = (folder / "browser_acl_rollback.sql").read_text(encoding="utf-8")
    tables = "api_rate_limit_buckets approved_employees audit_events authorization_requests authorization_resources branch_email_settings column_role_detections dataset_authorization dataset_change_proposals dataset_relationships delegations duplicate_column_pairs identity_bindings insightflow_schema_migrations invitations locations management_assignment_requests member_roles organization_members organizational_assignments organizations permissions plan_cache_invalidations principals query_history resource_grants role_permissions roles sections working_copy_assignments working_copy_authorization workspaces".split()
    sequences = "column_role_detections_id_seq dataset_columns_id_seq dataset_relationships_id_seq dataset_rows_row_id_seq duplicate_column_pairs_id_seq plan_cache_invalidations_id_seq query_history_id_seq".split()
    db = isolated_acl_connection
    for name in tables:
        db.exec_driver_sql(f"CREATE TABLE public.{name} (id integer)")
        db.exec_driver_sql(f"ALTER TABLE public.{name} ENABLE ROW LEVEL SECURITY")
        db.exec_driver_sql(f"GRANT ALL ON public.{name} TO anon, authenticated, service_role")
    for name in sequences:
        db.exec_driver_sql(f"CREATE SEQUENCE public.{name}")
        db.exec_driver_sql(f"GRANT ALL ON SEQUENCE public.{name} TO anon, authenticated, service_role")
    db.exec_driver_sql("GRANT SELECT(id) ON public.organization_members TO service_role")
    db.exec_driver_sql("CREATE TABLE public.datasets (id integer)")
    db.exec_driver_sql("ALTER TABLE public.datasets ENABLE ROW LEVEL SECURITY")
    db.exec_driver_sql("GRANT SELECT ON public.datasets TO authenticated")
    db.exec_driver_sql("""CREATE POLICY sample ON public.datasets FOR SELECT TO authenticated
        USING (EXISTS (SELECT FROM public.dataset_authorization)
           AND EXISTS (SELECT FROM public.resource_grants))""")
    db.exec_driver_sql("GRANT USAGE ON SCHEMA public TO anon, authenticated")

    def acl():
        return db.exec_driver_sql("""SELECT relname, relrowsecurity, a.grantor, a.grantee,
            a.privilege_type, a.is_grantable FROM pg_class c,
            LATERAL aclexplode(c.relacl) a WHERE relnamespace='public'::regnamespace
            ORDER BY 1,2,3,4,5,6""").all()

    original = acl()
    with db.begin_nested() as probe:
        db.exec_driver_sql("REVOKE UPDATE ON SEQUENCE query_history_id_seq FROM authenticated")
        changed = acl()
        with pytest.raises(DBAPIError, match="ACL drift"):
            with db.begin_nested():
                db.exec_driver_sql(forward)
        assert acl() == changed
        probe.rollback()
    db.exec_driver_sql(forward)
    hardened = acl()
    clients = set(db.scalars(text(
        "SELECT oid FROM pg_roles WHERE rolname IN ('anon','authenticated')"
    )))
    assert [r for r in original if r[3] not in clients] == [r for r in hardened if r[3] not in clients]
    assert db.scalar(text("SELECT has_column_privilege('service_role','public.organization_members','id','SELECT')"))
    for role in ("anon", "authenticated"):
        reads = db.execute(text("""SELECT relname FROM pg_class
            WHERE relnamespace='public'::regnamespace AND relkind='r'
              AND has_table_privilege(:role,oid,'SELECT')"""), {"role": role})
        expected_reads = {"dataset_authorization", "resource_grants", "datasets"}
        assert set(reads.scalars()) == (expected_reads if role == "authenticated" else set())
        with db.begin_nested() as scope:
            db.exec_driver_sql(f"SET LOCAL ROLE {role}")
            if role == "authenticated":
                assert db.exec_driver_sql("SELECT * FROM public.datasets").all() == []
            for stmt in ("SELECT * FROM public.organization_members",
                         "SELECT nextval('public.dataset_rows_row_id_seq')",
                         "TRUNCATE public.invitations"):
                with pytest.raises(DBAPIError) as denied:
                    with db.begin_nested():
                        db.exec_driver_sql(stmt)
                assert denied.value.orig.sqlstate == "42501"
            scope.rollback()
    db.exec_driver_sql(rollback)
    assert acl() == original
