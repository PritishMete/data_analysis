-- Application-owned relations only. Never alter provider-managed schemas.
-- The repository runner uses exec_driver_sql. Build identifiers with quote_ident.
DO $hardening$
DECLARE
    target record;
    client text;
    clients text[] := ARRAY['anon','authenticated','service_role'];
    admin_privileges text := 'TRUNCATE, TRIGGER, REFERENCES';
    app_tables text[] := ARRAY[
        'api_rate_limit_buckets',
        'approved_employees',
        'audit_events',
        'authorization_requests',
        'authorization_resources',
        'branch_email_settings',
        'column_role_detections',
        'dataset_authorization',
        'dataset_change_proposals',
        'dataset_columns',
        'dataset_copy_mandates',
        'dataset_relationships',
        'dataset_rows',
        'dataset_versions',
        'datasets',
        'delegations',
        'diagnostic_events',
        'diagnostic_sessions',
        'diagnostic_support_admins',
        'duplicate_column_pairs',
        'email_notification_opt_outs',
        'identity_bindings',
        'insightflow_company_admin_audit',
        'insightflow_company_admins',
        'insightflow_schema_migrations',
        'invitations',
        'locations',
        'management_assignment_requests',
        'manager_dataset_upload_grants',
        'member_roles',
        'oracle_dataset_jobs',
        'oracle_dataset_upload_reservations',
        'organization_employee_id_counters',
        'organization_member_profiles',
        'organization_members',
        'organizational_assignments',
        'organizations',
        'password_failed_verification_attempts',
        'permissions',
        'plan_cache_invalidations',
        'platform_backend_events',
        'principals',
        'query_history',
        'resource_grants',
        'role_permissions',
        'roles',
        'sections',
        'working_copy_assignments',
        'working_copy_authorization',
        'workspaces'
    ];
BEGIN
    IF EXISTS (SELECT FROM pg_roles WHERE rolname='insightflow_dataset_worker') THEN
        clients := array_append(clients,'insightflow_dataset_worker');
    END IF;
    IF current_setting('server_version_num')::integer >= 170000 THEN
        admin_privileges := admin_privileges || ', MAINTAIN';
    END IF;

    FOR target IN
        SELECT c.oid, c.relname FROM pg_class c
        WHERE c.relnamespace='public'::regnamespace AND c.relkind IN ('r','p')
          AND c.relname=ANY(app_tables)
    LOOP
        EXECUTE 'REVOKE ' || admin_privileges || ' ON TABLE public.' ||
            quote_ident(target.relname) || ' FROM PUBLIC';
        FOREACH client IN ARRAY clients LOOP
            EXECUTE 'REVOKE ' || admin_privileges || ' ON TABLE public.' ||
                quote_ident(target.relname) || ' FROM ' || quote_ident(client);
            IF has_table_privilege(client, target.oid, admin_privileges) THEN
                RAISE EXCEPTION USING MESSAGE = 'Review inherited administrative privileges for ' ||
                    client || ' on public.' || target.relname;
            END IF;
        END LOOP;
    END LOOP;

    -- The client dataset policies are read-only. No browser may advance or
    -- reset these counters. Preserve worker and backend sequence grants.
    FOR target IN
        SELECT c.oid, c.relname FROM pg_class c
        JOIN pg_depend d ON d.objid=c.oid AND d.classid='pg_class'::regclass
          AND d.refclassid='pg_class'::regclass AND d.deptype IN ('a','i')
        JOIN pg_class parent ON parent.oid=d.refobjid
        WHERE c.relnamespace='public'::regnamespace AND c.relkind='S'
          AND parent.relnamespace=c.relnamespace AND parent.relname=ANY(app_tables)
    LOOP
        EXECUTE 'REVOKE ALL ON SEQUENCE public.' || quote_ident(target.relname) ||
            ' FROM PUBLIC, anon, authenticated';
        IF has_sequence_privilege('anon',target.oid,'SELECT, USAGE, UPDATE')
           OR has_sequence_privilege('authenticated',target.oid,'SELECT, USAGE, UPDATE') THEN
            RAISE EXCEPTION USING MESSAGE = 'Review inherited sequence privileges on ' || target.relname;
        END IF;
    END LOOP;

    -- Default ACLs belong to the creator. Do not assume provider admin rights.
    FOR target IN
        SELECT rolname FROM pg_roles
        WHERE rolname IN (current_user,'postgres','supabase_admin')
          AND pg_has_role(current_user,oid,'MEMBER')
    LOOP
        EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE ' || quote_ident(target.rolname) ||
            ' IN SCHEMA public REVOKE ' || admin_privileges ||
            ' ON TABLES FROM PUBLIC, anon, authenticated, service_role';
        EXECUTE 'ALTER DEFAULT PRIVILEGES FOR ROLE ' || quote_ident(target.rolname) ||
            ' IN SCHEMA public REVOKE ALL ON SEQUENCES FROM PUBLIC, anon, authenticated';
    END LOOP;
END
$hardening$;
