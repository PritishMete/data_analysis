-- Row-level security does not govern whole-table TRUNCATE privileges.
DO $privileges$
DECLARE
    target regclass;
BEGIN
    FOREACH target IN ARRAY ARRAY[
        'public.identity_bindings'::regclass,
        'public.organization_members'::regclass,
        'public.member_roles'::regclass,
        'public.organizational_assignments'::regclass,
        'public.dataset_authorization'::regclass,
        'public.resource_grants'::regclass,
        'public.working_copy_authorization'::regclass,
        'public.working_copy_assignments'::regclass,
        'public.manager_dataset_upload_grants'::regclass,
        'public.dataset_change_proposals'::regclass
    ] LOOP
        EXECUTE 'REVOKE TRUNCATE ON TABLE ' || target::text || ' FROM PUBLIC, anon, authenticated';
        IF has_table_privilege('anon', target, 'TRUNCATE')
           OR has_table_privilege('authenticated', target, 'TRUNCATE') THEN
            RAISE EXCEPTION USING MESSAGE = 'Client retains TRUNCATE on ' || target::text;
        END IF;
    END LOOP;
END
$privileges$;
