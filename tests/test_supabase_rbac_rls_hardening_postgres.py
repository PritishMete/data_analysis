import os
from pathlib import Path

import pytest
from sqlalchemy import create_engine, text


MIGRATION = (
    Path(__file__).resolve().parents[1]
    / "migrations"
    / "0049_rbac_rls_and_privilege_hardening.sql"
)


def test_rbac_rls_and_privilege_migration_on_disposable_postgres():
    database_url = os.environ.get("AUTHZ_TEST_DATABASE_URL", "").strip()
    if not database_url:
        pytest.skip("AUTHZ_TEST_DATABASE_URL is only configured in disposable PostgreSQL CI.")

    engine = create_engine(database_url, future=True)
    uid_head = "11111111-1111-1111-1111-111111111111"
    uid_manager = "22222222-2222-2222-2222-222222222222"
    uid_viewer = "33333333-3333-3333-3333-333333333333"
    uid_lead = "44444444-4444-4444-4444-444444444444"
    uid_suspended = "55555555-5555-5555-5555-555555555555"
    uid_revoked = "66666666-6666-6666-6666-666666666666"
    uid_owner = "77777777-7777-7777-7777-777777777777"

    try:
        with engine.connect() as conn:
            tx = conn.begin()
            try:
                conn.exec_driver_sql("""
                    DO $roles$
                    DECLARE role_name text;
                    BEGIN
                        FOREACH role_name IN ARRAY ARRAY[
                            'anon','authenticated','service_role',
                            'insightflow_dataset_worker'
                        ]
                        LOOP
                            IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname=role_name) THEN
                                EXECUTE format('CREATE ROLE %I NOLOGIN', role_name);
                            END IF;
                        END LOOP;
                    END;
                    $roles$;
                    CREATE SCHEMA IF NOT EXISTS auth;
                    CREATE SCHEMA IF NOT EXISTS private;
                    CREATE SCHEMA IF NOT EXISTS storage;
                    CREATE OR REPLACE FUNCTION private.insightflow_principal_id()
                    RETURNS text LANGUAGE sql STABLE
                    AS $principal$ SELECT NULL::text $principal$;
                    GRANT EXECUTE ON FUNCTION private.insightflow_principal_id() TO authenticated;
                    CREATE OR REPLACE FUNCTION auth.uid()
                    RETURNS uuid LANGUAGE sql STABLE
                    AS $uid$ SELECT nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $uid$;
                """)
                conn.exec_driver_sql("""
                    DROP TABLE IF EXISTS public.role_permissions CASCADE;
                    DROP TABLE IF EXISTS public.rbac_truncate_existing CASCADE;
                    DROP TABLE IF EXISTS public.rbac_truncate_after_postgres CASCADE;
                    DROP TABLE IF EXISTS public.identity_bindings CASCADE;
                    DROP TABLE IF EXISTS public.organization_members CASCADE;
                    DROP TABLE IF EXISTS public.organizations CASCADE;
                    DROP TABLE IF EXISTS public.workspaces CASCADE;
                    DROP TABLE IF EXISTS public.organizational_assignments CASCADE;
                    DROP TABLE IF EXISTS public.member_roles CASCADE;
                    DROP TABLE IF EXISTS public.locations CASCADE;
                    DROP TABLE IF EXISTS public.dataset_authorization CASCADE;
                    DROP TABLE IF EXISTS public.resource_grants CASCADE;
                    DROP TABLE IF EXISTS public.datasets CASCADE;
                    DROP TABLE IF EXISTS public.dataset_versions CASCADE;
                    DROP TABLE IF EXISTS public.dataset_columns CASCADE;
                    DROP TABLE IF EXISTS public.dataset_rows CASCADE;

                    CREATE TABLE public.rbac_truncate_existing(id integer);
                    GRANT ALL ON public.rbac_truncate_existing TO anon, authenticated;
                    CREATE TABLE public.role_permissions(role_id text, permission_id text);
                    INSERT INTO public.role_permissions VALUES ('branch_head','policies.manage');

                    CREATE TABLE public.identity_bindings(
                        provider text, provider_subject text, principal_id text, status text
                    );
                    CREATE TABLE public.organization_members(
                        organization_id text, principal_id text, workspace_id text, status text
                    );
                    CREATE TABLE public.organizations(organization_id text, status text);
                    CREATE TABLE public.workspaces(
                        workspace_id text, organization_id text, status text
                    );
                    CREATE TABLE public.organizational_assignments(
                        organization_id text, principal_id text, role_id text,
                        location_id text, section_id text, status text
                    );
                    CREATE TABLE public.member_roles(
                        organization_id text, principal_id text, role_id text
                    );
                    CREATE TABLE public.locations(
                        organization_id text, location_id text, status text
                    );
                    CREATE TABLE public.dataset_authorization(
                        organization_id text, dataset_id text, location_id text, status text
                    );
                    CREATE TABLE public.resource_grants(
                        organization_id text, resource_id text, principal_id text, permissions jsonb
                    );
                    CREATE TABLE public.datasets(
                        organization_id text, dataset_id text, status text
                    );
                    CREATE TABLE public.dataset_versions(
                        version_pk text, dataset_id text, status text
                    );
                    CREATE TABLE public.dataset_columns(
                        dataset_id text, version_pk text
                    );
                    CREATE TABLE public.dataset_rows(version_pk text);

                    ALTER TABLE public.datasets ENABLE ROW LEVEL SECURITY;
                    ALTER TABLE public.dataset_versions ENABLE ROW LEVEL SECURITY;
                    ALTER TABLE public.dataset_columns ENABLE ROW LEVEL SECURITY;
                    ALTER TABLE public.dataset_rows ENABLE ROW LEVEL SECURITY;

                    INSERT INTO public.organizations VALUES
                        ('org-1','active'),('org-2','active'),('org-inactive','inactive');
                    INSERT INTO public.workspaces VALUES
                        ('workspace-1','org-1','active'),
                        ('workspace-2','org-2','active'),
                        ('workspace-inactive','org-inactive','active'),
                        ('workspace-disabled','org-1','inactive');
                    INSERT INTO public.locations VALUES
                        ('org-1','branch-1','active'),('org-1','branch-2','active'),
                        ('org-2','branch-1','active');
                    INSERT INTO public.identity_bindings VALUES
                        ('supabase','11111111-1111-1111-1111-111111111111','p-head','active'),
                        ('supabase','22222222-2222-2222-2222-222222222222','p-manager','active'),
                        ('supabase','33333333-3333-3333-3333-333333333333','p-viewer','active'),
                        ('supabase','44444444-4444-4444-4444-444444444444','p-lead','active'),
                        ('supabase','55555555-5555-5555-5555-555555555555','p-suspended','active'),
                        ('supabase','66666666-6666-6666-6666-666666666666','p-revoked','revoked'),
                        ('supabase','77777777-7777-7777-7777-777777777777','p-owner','active'),
                        ('supabase','88888888-8888-8888-8888-888888888888','p-org-inactive','active'),
                        ('supabase','99999999-9999-9999-9999-999999999999','p-workspace-inactive','active');
                    INSERT INTO public.organization_members VALUES
                        ('org-1','p-head','workspace-1','active'),
                        ('org-1','p-manager','workspace-1','active'),
                        ('org-1','p-viewer','workspace-1','active'),
                        ('org-1','p-lead','workspace-1','active'),
                        ('org-1','p-suspended','workspace-1','suspended'),
                        ('org-1','p-revoked','workspace-1','active'),
                        ('org-1','p-owner','workspace-1','active'),
                        ('org-inactive','p-org-inactive','workspace-inactive','active'),
                        ('org-1','p-workspace-inactive','workspace-disabled','active');
                    INSERT INTO public.organizational_assignments VALUES
                        ('org-1','p-head','branch_head','branch-1',NULL,'active'),
                        ('org-1','p-manager','manager','branch-1',NULL,'active'),
                        ('org-1','p-viewer','external_viewer','branch-1',NULL,'active'),
                        ('org-1','p-lead','team_lead','branch-1','section-1','active'),
                        ('org-1','p-suspended','branch_head','branch-1',NULL,'active'),
                        ('org-1','p-revoked','branch_head','branch-1',NULL,'active'),
                        ('org-1','p-owner','organization_owner',NULL,NULL,'active'),
                        ('org-inactive','p-org-inactive','branch_head','branch-1',NULL,'active'),
                        ('org-1','p-workspace-inactive','branch_head','branch-1',NULL,'active');
                    INSERT INTO public.member_roles
                    SELECT organization_id,principal_id,role_id FROM public.organizational_assignments;
                    INSERT INTO public.dataset_authorization VALUES
                        ('org-1','ds-branch-1','branch-1','active'),
                        ('org-1','ds-branch-2','branch-2','active'),
                        ('org-2','ds-other-org','branch-1','active'),
                        ('org-inactive','ds-inactive-org','branch-1','active');
                    INSERT INTO public.datasets VALUES
                        ('org-1','ds-branch-1','ready'),
                        ('org-1','ds-branch-2','ready'),
                        ('org-2','ds-other-org','ready'),
                        ('org-inactive','ds-inactive-org','ready');
                    INSERT INTO public.dataset_versions VALUES
                        ('v-1','ds-branch-1','ready'),
                        ('v-2','ds-branch-2','ready'),
                        ('v-3','ds-other-org','ready'),
                        ('v-4','ds-inactive-org','ready');
                    INSERT INTO public.dataset_columns VALUES
                        ('ds-branch-1','v-1'),('ds-branch-2','v-2'),('ds-other-org','v-3'),('ds-inactive-org','v-4');
                    INSERT INTO public.dataset_rows VALUES ('v-1'),('v-2'),('v-3'),('v-4');
                    INSERT INTO public.resource_grants VALUES
                        ('org-1','ds-branch-2','p-head','["dataset.view_original"]'),
                        ('org-1','ds-branch-2','p-manager','["dataset.view_original"]'),
                        ('org-1','ds-branch-1','p-viewer','["dataset.view_original"]'),
                        ('org-1','ds-branch-1','p-lead','["dataset.view_original"]'),
                        ('org-1','ds-branch-1','p-suspended','["dataset.view_original"]'),
                        ('org-1','ds-branch-1','p-revoked','["dataset.view_original"]');
                """)
                conn.exec_driver_sql("""
                    ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
                        GRANT ALL ON TABLES TO anon, authenticated;

                """)
                conn.exec_driver_sql(MIGRATION.read_text(encoding="utf-8"))
                assert conn.execute(text("SELECT count(*) FROM public.role_permissions WHERE role_id='branch_head' AND permission_id='policies.manage'")).scalar_one() == 0

                conn.exec_driver_sql("""
                    CREATE TABLE public.rbac_truncate_after_postgres(id integer);
                """)
                privilege_rows = conn.execute(text("""
                    SELECT
                      has_table_privilege('anon','public.rbac_truncate_existing','TRUNCATE') AS anon_existing,
                      has_table_privilege('authenticated','public.rbac_truncate_existing','TRUNCATE') AS auth_existing,
                      has_table_privilege('anon','public.rbac_truncate_after_postgres','TRUNCATE') AS anon_postgres_future,
                      has_table_privilege('authenticated','public.rbac_truncate_after_postgres','TRUNCATE') AS auth_postgres_future
                """)).mappings().one()
                assert not any(privilege_rows.values())
                assert not conn.execute(text("""
                    SELECT has_function_privilege('anon',
                        'private.insightflow_can_read_managed_dataset(text,text)','EXECUTE')
                """)).scalar_one()
                assert conn.execute(text("""
                    SELECT has_function_privilege('authenticated',
                        'private.insightflow_can_read_managed_dataset(text,text)','EXECUTE')
                """)).scalar_one()
                assert not conn.execute(text("""
                    SELECT has_function_privilege('authenticated',
                        'private.insightflow_principal_id()','EXECUTE')
                """)).scalar_one()

                def visible(uid, query):
                    conn.execute(
                        text("SELECT set_config('request.jwt.claim.sub', :uid, false)"),
                        {"uid": uid},
                    )
                    return conn.execute(text(query)).scalars().all()

                conn.exec_driver_sql("GRANT USAGE ON SCHEMA public, auth TO authenticated")
                conn.exec_driver_sql("GRANT SELECT, INSERT, UPDATE, DELETE ON public.datasets, public.dataset_versions, public.dataset_columns, public.dataset_rows TO authenticated")
                conn.exec_driver_sql("GRANT USAGE ON SCHEMA private TO authenticated")
                conn.exec_driver_sql("SET ROLE authenticated")
                assert visible(uid_head, "SELECT dataset_id FROM public.datasets ORDER BY dataset_id") == ["ds-branch-1"]
                assert visible(uid_manager, "SELECT dataset_id FROM public.datasets ORDER BY dataset_id") == ["ds-branch-1"]
                assert visible(uid_owner, "SELECT dataset_id FROM public.datasets ORDER BY dataset_id") == ["ds-branch-1", "ds-branch-2"]
                assert visible(uid_viewer, "SELECT dataset_id FROM public.datasets ORDER BY dataset_id") == ["ds-branch-1"]
                assert visible(uid_lead, "SELECT dataset_id FROM public.datasets ORDER BY dataset_id") == []
                assert visible(uid_suspended, "SELECT dataset_id FROM public.datasets ORDER BY dataset_id") == []
                assert visible(uid_revoked, "SELECT dataset_id FROM public.datasets ORDER BY dataset_id") == []
                assert visible("88888888-8888-8888-8888-888888888888", "SELECT dataset_id FROM public.datasets ORDER BY dataset_id") == []
                assert visible("99999999-9999-9999-9999-999999999999", "SELECT dataset_id FROM public.datasets ORDER BY dataset_id") == []
                assert visible("88888888-8888-8888-8888-888888888888", "SELECT dataset_id FROM public.datasets WHERE dataset_id='ds-inactive-org'") == []

                assert visible(uid_head, "SELECT version_pk FROM public.dataset_versions ORDER BY version_pk") == ["v-1"]
                assert visible(uid_suspended, "SELECT version_pk FROM public.dataset_versions") == []
                assert visible(uid_head, "SELECT version_pk FROM public.dataset_rows ORDER BY version_pk") == ["v-1"]
                assert visible(uid_suspended, "SELECT version_pk FROM public.dataset_rows") == []
                assert visible(uid_viewer, "SELECT version_pk FROM public.dataset_columns ORDER BY version_pk") == ["v-1"]
                assert visible(uid_suspended, "SELECT version_pk FROM public.dataset_columns") == []
                # Removing the explicit External Viewer share takes effect on the next request.
                conn.exec_driver_sql("RESET ROLE")
                conn.exec_driver_sql("DELETE FROM public.resource_grants WHERE principal_id='p-viewer' AND resource_id='ds-branch-1'")
                conn.exec_driver_sql("SET ROLE authenticated")
                assert visible(uid_viewer, "SELECT dataset_id FROM public.datasets ORDER BY dataset_id") == []
                # A membership suspension during an already-issued JWT session is immediate.
                conn.exec_driver_sql("RESET ROLE")
                conn.exec_driver_sql("UPDATE public.organization_members SET status='suspended' WHERE principal_id='p-head'")
                conn.exec_driver_sql("SET ROLE authenticated")
                assert visible(uid_head, "SELECT dataset_id FROM public.datasets ORDER BY dataset_id") == []
                # Authenticated has table DML grants in the production default ACL,
                # but no write policy: direct writes must still fail closed.
                conn.exec_driver_sql("SAVEPOINT denied_write")
                with pytest.raises(Exception):
                    conn.exec_driver_sql("INSERT INTO public.datasets(organization_id,dataset_id,status) VALUES ('org-1','forged','ready')")
                conn.exec_driver_sql("ROLLBACK TO SAVEPOINT denied_write")
                conn.exec_driver_sql("RELEASE SAVEPOINT denied_write")
                conn.exec_driver_sql("RESET ROLE")

                conn.execute(text("SET LOCAL ROLE postgres"))
                assert conn.execute(text("""
                    SELECT NOT has_table_privilege('authenticated',
                        'public.rbac_truncate_existing','TRUNCATE')
                """)).scalar_one()
            finally:
                tx.rollback()
    finally:
        engine.dispose()
