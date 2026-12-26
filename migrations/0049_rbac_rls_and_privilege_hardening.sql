BEGIN;

-- Branch Heads have full authority inside their own branch, not authority to
-- edit organization-wide authorization policy definitions.
DELETE FROM public.role_permissions
WHERE role_id='branch_head' AND permission_id='policies.manage';

-- This legacy helper is no longer referenced by any client-facing RLS policy.
-- Remove its authenticated execution grant so future policies cannot
-- accidentally reintroduce identity-only authorization.
REVOKE ALL ON FUNCTION private.insightflow_principal_id()
    FROM PUBLIC, anon, authenticated;

-- Mirror the backend's current role + membership + scope decision at the
-- direct Supabase Data API boundary. A resource grant alone must not preserve
-- access after membership, organization, workspace, identity, or scope changes.
CREATE OR REPLACE FUNCTION private.insightflow_can_read_managed_dataset(
    p_organization_id text,
    p_dataset_id text
)
RETURNS boolean
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = ''
AS $function$
    SELECT EXISTS (
        SELECT 1
        FROM public.identity_bindings b
        JOIN public.organization_members m
          ON m.principal_id=b.principal_id
         AND m.organization_id=p_organization_id
        JOIN public.organizations o
          ON o.organization_id=m.organization_id
        JOIN public.workspaces w
          ON w.workspace_id=m.workspace_id
         AND w.organization_id=m.organization_id
        JOIN public.dataset_authorization da
          ON da.organization_id=m.organization_id
         AND da.dataset_id=p_dataset_id
        JOIN public.datasets ds
          ON ds.organization_id=da.organization_id
         AND ds.dataset_id=da.dataset_id
         AND ds.status='ready'
        WHERE b.provider='supabase'
          AND b.provider_subject=(SELECT auth.uid()::text)
          AND b.status='active'
          AND m.status='active'
          AND o.status='active'
          AND w.status='active'
          AND da.status='active'
          AND da.organization_id=p_organization_id
          AND (
            -- Organization Owner: organization-wide read authority.
            EXISTS (
                SELECT 1
                FROM public.organizational_assignments oa
                JOIN public.member_roles mr
                  ON mr.organization_id=oa.organization_id
                 AND mr.principal_id=oa.principal_id
                 AND mr.role_id=oa.role_id
                WHERE oa.organization_id=m.organization_id
                  AND oa.principal_id=m.principal_id
                  AND oa.role_id='organization_owner'
                  AND oa.status='active'
            )
            OR
            -- Branch Head: exactly one active branch, and this dataset belongs
            -- to that branch. Stale grants cannot cross the branch boundary.
            (
                da.location_id IS NOT NULL
                AND EXISTS (
                    SELECT 1
                    FROM public.organizational_assignments oa
                    JOIN public.member_roles mr
                      ON mr.organization_id=oa.organization_id
                     AND mr.principal_id=oa.principal_id
                     AND mr.role_id=oa.role_id
                    JOIN public.locations l
                      ON l.organization_id=oa.organization_id
                     AND l.location_id=oa.location_id
                    WHERE oa.organization_id=m.organization_id
                      AND oa.principal_id=m.principal_id
                      AND oa.role_id='branch_head'
                      AND oa.status='active'
                      AND oa.location_id=da.location_id
                      AND l.status='active'
                )
                AND (
                    SELECT count(DISTINCT scoped.location_id)
                    FROM public.organizational_assignments scoped
                    JOIN public.member_roles mr
                      ON mr.organization_id=scoped.organization_id
                     AND mr.principal_id=scoped.principal_id
                     AND mr.role_id=scoped.role_id
                    JOIN public.locations l
                      ON l.organization_id=scoped.organization_id
                     AND l.location_id=scoped.location_id
                    WHERE scoped.organization_id=m.organization_id
                      AND scoped.principal_id=m.principal_id
                      AND scoped.role_id='branch_head'
                      AND scoped.status='active'
                      AND scoped.location_id IS NOT NULL
                      AND l.status='active'
                ) = 1
            )
            OR
            -- Manager: branch-scoped original access only when no active
            -- Branch Head role takes precedence for this principal.
            (
                da.location_id IS NOT NULL
                AND NOT EXISTS (
                    SELECT 1
                    FROM public.organizational_assignments bh
                    JOIN public.member_roles bhmr
                      ON bhmr.organization_id=bh.organization_id
                     AND bhmr.principal_id=bh.principal_id
                     AND bhmr.role_id=bh.role_id
                    JOIN public.locations bhl
                      ON bhl.organization_id=bh.organization_id
                     AND bhl.location_id=bh.location_id
                    WHERE bh.organization_id=m.organization_id
                      AND bh.principal_id=m.principal_id
                      AND bh.role_id='branch_head'
                      AND bh.status='active'
                      AND bhl.status='active'
                )
                AND EXISTS (
                    SELECT 1
                    FROM public.organizational_assignments oa
                    JOIN public.member_roles mr
                      ON mr.organization_id=oa.organization_id
                     AND mr.principal_id=oa.principal_id
                     AND mr.role_id=oa.role_id
                    JOIN public.locations l
                      ON l.organization_id=oa.organization_id
                     AND l.location_id=oa.location_id
                    WHERE oa.organization_id=m.organization_id
                      AND oa.principal_id=m.principal_id
                      AND oa.role_id='manager'
                      AND oa.status='active'
                      AND oa.location_id=da.location_id
                      AND l.status='active'
                )
            )
            OR
            -- External Viewer: only an explicitly shared original dataset.
            (
                NOT EXISTS (
                    SELECT 1
                    FROM public.organizational_assignments elevated
                    JOIN public.member_roles elevated_mr
                      ON elevated_mr.organization_id=elevated.organization_id
                     AND elevated_mr.principal_id=elevated.principal_id
                     AND elevated_mr.role_id=elevated.role_id
                    WHERE elevated.organization_id=m.organization_id
                      AND elevated.principal_id=m.principal_id
                      AND elevated.role_id IN ('organization_owner','branch_head','manager')
                      AND elevated.status='active'
                )
                AND EXISTS (
                    SELECT 1
                    FROM public.organizational_assignments oa
                    JOIN public.member_roles mr
                      ON mr.organization_id=oa.organization_id
                     AND mr.principal_id=oa.principal_id
                     AND mr.role_id=oa.role_id
                    JOIN public.locations l
                      ON l.organization_id=oa.organization_id
                     AND l.location_id=oa.location_id
                    WHERE oa.organization_id=m.organization_id
                      AND oa.principal_id=m.principal_id
                      AND oa.role_id='external_viewer'
                      AND oa.status='active'
                      AND oa.location_id IS NOT NULL
                      AND l.status='active'
                )
                AND EXISTS (
                    SELECT 1
                    FROM public.resource_grants rg
                    WHERE rg.organization_id=da.organization_id
                      AND rg.resource_id=da.dataset_id
                      AND rg.principal_id=m.principal_id
                      AND rg.permissions ? 'dataset.view_original'
                )
            )
          )
    );
$function$;

REVOKE ALL ON FUNCTION private.insightflow_can_read_managed_dataset(text, text)
    FROM PUBLIC, anon;
GRANT USAGE ON SCHEMA private TO authenticated;
GRANT EXECUTE ON FUNCTION private.insightflow_can_read_managed_dataset(text, text)
    TO authenticated;

DROP POLICY IF EXISTS managed_datasets_select ON public.datasets;
CREATE POLICY managed_datasets_select
    ON public.datasets
    FOR SELECT TO authenticated
    USING (
        status='ready'
        AND private.insightflow_can_read_managed_dataset(
            organization_id::text, dataset_id::text
        )
    );

DROP POLICY IF EXISTS managed_dataset_versions_select ON public.dataset_versions;
CREATE POLICY managed_dataset_versions_select
    ON public.dataset_versions
    FOR SELECT TO authenticated
    USING (
        status='ready'
        AND EXISTS (
            SELECT 1
            FROM public.datasets ds
            WHERE ds.dataset_id=dataset_versions.dataset_id
              AND ds.status='ready'
              AND private.insightflow_can_read_managed_dataset(
                  ds.organization_id::text, ds.dataset_id::text
              )
        )
    );

DROP POLICY IF EXISTS managed_dataset_columns_select ON public.dataset_columns;
CREATE POLICY managed_dataset_columns_select
    ON public.dataset_columns
    FOR SELECT TO authenticated
    USING (
        EXISTS (
            SELECT 1
            FROM public.dataset_versions v
            WHERE v.version_pk=dataset_columns.version_pk
              AND v.dataset_id=dataset_columns.dataset_id
              AND v.status='ready'
        )
    );

DROP POLICY IF EXISTS managed_dataset_rows_select ON public.dataset_rows;
CREATE POLICY managed_dataset_rows_select
    ON public.dataset_rows
    FOR SELECT TO authenticated
    USING (
        EXISTS (
            SELECT 1
            FROM public.dataset_versions v
            WHERE v.version_pk=dataset_rows.version_pk
              AND v.status='ready'
        )
    );

-- TRUNCATE bypasses row-level policies. Remove it from every current API
-- table, and from future public/storage tables created by either migration
-- owner used by the Supabase project.
REVOKE TRUNCATE ON ALL TABLES IN SCHEMA public
    FROM PUBLIC, anon, authenticated;

-- All application tables in public are owned by postgres in the inspected
-- project. The postgres migration role can safely harden its own defaults.
ALTER DEFAULT PRIVILEGES FOR ROLE postgres IN SCHEMA public
    REVOKE TRUNCATE ON TABLES FROM PUBLIC, anon, authenticated;

-- Supabase's storage tables are owned by supabase_storage_admin and already
-- grant no TRUNCATE to anon/authenticated. Its Storage RLS policies remain
-- explicitly deny-by-default for the managed-datasets bucket. The postgres
-- migration role cannot alter supabase_admin's default ACL; see the audit
-- report for the owner-level follow-up.

COMMIT;
