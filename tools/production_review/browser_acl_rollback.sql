-- EMERGENCY ROLLBACK ONLY. Restores excessive privileges. Requires separate approval.
-- Manual snapshot-specific migration. Not part of the automatic migration chain.
-- Requires postgres and the reviewed 32-table, seven-sequence ACL snapshot.
-- Execute as ONE statement in a reviewed transaction. Reject drift, including partial application.
DO $browser_acl$
DECLARE
    restoring CONSTANT boolean := true;
    targets CONSTANT text[] := ARRAY[
        'api_rate_limit_buckets',
        'approved_employees',
        'audit_events',
        'authorization_requests',
        'authorization_resources',
        'branch_email_settings',
        'column_role_detections',
        'dataset_authorization',
        'dataset_change_proposals',
        'dataset_relationships',
        'delegations',
        'duplicate_column_pairs',
        'identity_bindings',
        'insightflow_schema_migrations',
        'invitations',
        'locations',
        'management_assignment_requests',
        'member_roles',
        'organization_members',
        'organizational_assignments',
        'organizations',
        'permissions',
        'plan_cache_invalidations',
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
    sequences CONSTANT text[] := ARRAY[
        'column_role_detections_id_seq',
        'dataset_columns_id_seq',
        'dataset_relationships_id_seq',
        'dataset_rows_row_id_seq',
        'duplicate_column_pairs_id_seq',
        'plan_cache_invalidations_id_seq',
        'query_history_id_seq'
    ];
    item text;
    client text;
    kind text;
    rights text[];
    expected text[];
    actual text[];
    obj oid;
    phase integer;
    priv text;
BEGIN
    IF current_user <> 'postgres' THEN
        RAISE EXCEPTION 'Review requires execution as the verified object owner postgres';
    END IF;
    PERFORM set_config('lock_timeout','2s',true);
    IF EXISTS (SELECT FROM pg_roles WHERE rolname IN ('anon','authenticated')
               AND (rolsuper OR rolbypassrls OR oid IN (SELECT member FROM pg_auth_members))) THEN
        RAISE EXCEPTION 'Unexpected client role attributes or inheritance';
    END IF;
    FOR phase IN 0..1 LOOP
        FOREACH item IN ARRAY (targets || sequences) LOOP
            kind := CASE WHEN item=ANY(targets) THEN 'TABLE' ELSE 'SEQUENCE' END;
            SELECT oid INTO STRICT obj FROM pg_class
            WHERE relnamespace='public'::regnamespace AND relname=item
              AND relowner=current_user::regrole
              AND ((kind='TABLE' AND relkind='r' AND relrowsecurity)
                   OR (kind='SEQUENCE' AND relkind='S'));
            IF kind='TABLE' AND EXISTS (
                SELECT FROM pg_policy WHERE polrelid=obj AND
                polroles && ARRAY[0::oid,'anon'::regrole::oid,'authenticated'::regrole::oid]
            ) THEN
                RAISE EXCEPTION USING MESSAGE='Review new client policy on ' || item;
            END IF;
            rights := CASE WHEN kind='TABLE' THEN
                ARRAY['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','REFERENCES','TRIGGER']
                ELSE ARRAY['SELECT','UPDATE','USAGE'] END;
            IF kind='TABLE' AND current_setting('server_version_num')::int >= 170000 THEN
                rights := array_append(rights,'MAINTAIN');
            END IF;
            FOREACH client IN ARRAY ARRAY['anon','authenticated'] LOOP
                IF client='authenticated' AND item IN ('dataset_authorization','resource_grants') THEN
                    -- Four existing dataset SELECT policies depend on these relations.
                    rights := array_remove(rights,'SELECT');
                END IF;
                expected := CASE WHEN (phase=0) <> restoring THEN rights ELSE ARRAY[]::text[] END;
                IF client='authenticated' AND item IN ('dataset_authorization','resource_grants') THEN
                    expected := array_append(expected,'SELECT');
                END IF;
                SELECT coalesce(array_agg(a.privilege_type),ARRAY[]::text[]) INTO actual
                FROM pg_class c CROSS JOIN LATERAL aclexplode(c.relacl) a
                WHERE c.oid=obj AND a.grantee=client::regrole;
                IF NOT (actual @> expected AND actual <@ expected) OR EXISTS (
                    SELECT FROM pg_class c CROSS JOIN LATERAL aclexplode(c.relacl) a
                    WHERE c.oid=obj AND (a.grantee=0 OR (a.grantee=client::regrole AND
                          (a.grantor<>c.relowner OR a.is_grantable)))
                ) THEN
                    RAISE EXCEPTION USING MESSAGE='ACL drift for ' || client || ' on ' || item;
                END IF;
                IF phase=0 THEN
                    EXECUTE (CASE WHEN restoring THEN 'GRANT ' ELSE 'REVOKE ' END)
                         || array_to_string(rights,', ') || ' ON ' || kind || ' public.' || quote_ident(item)
                         || (CASE WHEN restoring THEN ' TO ' ELSE ' FROM ' END) || quote_ident(client);
                ELSE
                    FOREACH priv IN ARRAY rights LOOP
                        IF (CASE WHEN kind='TABLE' THEN has_table_privilege(client,obj,priv)
                                 ELSE has_sequence_privilege(client,obj,priv) END) <> restoring THEN
                            RAISE EXCEPTION USING MESSAGE='Effective ACL mismatch on ' || item;
                        END IF;
                    END LOOP;
                END IF;
            END LOOP;
        END LOOP;
    END LOOP;
END
$browser_acl$;
