-- Read only. The same ten objects as migration 0046. Missing objects stay visible.
WITH targets(name) AS (VALUES
 ('identity_bindings'), ('organization_members'), ('member_roles'),
 ('organizational_assignments'), ('dataset_authorization'), ('resource_grants'),
 ('working_copy_authorization'), ('working_copy_assignments'),
 ('manager_dataset_upload_grants'), ('dataset_change_proposals'))
SELECT t.name, c.oid IS NOT NULL AS present,
       pg_get_userbyid(c.relowner) AS owner,
       EXISTS (SELECT FROM aclexplode(c.relacl) a WHERE a.grantee=0 AND a.privilege_type='TRUNCATE') AS public_truncate,
       has_table_privilege('anon',c.oid,'TRUNCATE') AS anon_truncate,
       has_table_privilege('authenticated',c.oid,'TRUNCATE') AS authenticated_truncate,
       has_table_privilege('service_role',c.oid,'TRUNCATE') AS service_truncate
FROM targets t LEFT JOIN pg_class c ON c.relnamespace='public'::regnamespace
 AND c.relname=t.name AND c.relkind IN ('r','p') ORDER BY 1;

-- Default ACLs are keyed to the actual creator, not just the schema owner.
-- Include global built-in defaults, especially PUBLIC EXECUTE on functions.
WITH creators AS (
    SELECT oid, rolname FROM pg_roles WHERE rolname IN (current_user,'postgres','supabase_admin')
), kinds(kind) AS (VALUES ('r'::"char"),('S'::"char"),('f'::"char")),
scope(ns) AS (VALUES (0::oid),('public'::regnamespace::oid))
SELECT r.rolname AS creator, pg_get_userbyid(a.grantor) AS grantor,
       CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END AS grantee,
       CASE WHEN s.ns=0 THEN 'global' ELSE 'public' END AS scope,
       k.kind, pg_has_role(current_user,r.oid,'MEMBER') AS member,
       array_agg(a.privilege_type ORDER BY a.privilege_type) AS privileges
FROM creators r CROSS JOIN kinds k CROSS JOIN scope s
LEFT JOIN pg_default_acl d ON d.defaclrole=r.oid AND d.defaclnamespace=s.ns AND d.defaclobjtype=k.kind
CROSS JOIN LATERAL aclexplode(coalesce(d.defaclacl,CASE WHEN s.ns=0 THEN
    acldefault(CASE WHEN k.kind='S' THEN 's'::"char" ELSE k.kind END,r.oid) END)) a
WHERE a.grantee<>r.oid
GROUP BY 1,2,3,4,5,6 ORDER BY 1,4,5,3;

-- Effective object checks for staging. For a disposable canary use the names
-- if_acl_probe, if_acl_probe_id_seq and if_acl_probe() in public.
WITH clients AS (
    SELECT rolname FROM pg_roles WHERE rolname IN
        ('anon','authenticated','service_role','insightflow_dataset_worker')
)
SELECT current_user AS operator, rolname,
       has_table_privilege(rolname,to_regclass('public.if_acl_probe'),
         CASE WHEN current_setting('server_version_num')::integer >= 170000
              THEN 'TRUNCATE,TRIGGER,REFERENCES,MAINTAIN'
              ELSE 'TRUNCATE,TRIGGER,REFERENCES' END) AS has_any_admin,
       has_sequence_privilege(rolname,to_regclass('public.if_acl_probe_id_seq'),
         'SELECT,UPDATE,USAGE') AS has_any_sequence,
       has_function_privilege(rolname,to_regprocedure('public.if_acl_probe()'),
         'EXECUTE') AS can_execute
FROM clients ORDER BY rolname;
-- NULL means the object was absent. It must not be recorded as a pass.

-- Provider handoff. Capture inherited memberships even with nested role grants.
SELECT client.rolname AS client, parent.rolname AS parent_role,
       pg_has_role(client.oid, parent.oid, 'USAGE') AS effective_without_set_role
FROM pg_roles client CROSS JOIN pg_roles parent
WHERE client.rolname IN ('anon','authenticated','service_role')
  AND client.oid <> parent.oid AND pg_has_role(client.oid, parent.oid, 'MEMBER')
ORDER BY 1,2;

-- A global PUBLIC default may apply even when the function ACL is NULL.
-- Aggregate by owner and grantor. Keep provider internals out of reports.
SELECT pg_get_userbyid(p.proowner) AS routine_owner,
       pg_get_userbyid(a.grantor) AS grantor,
       CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END AS grantee,
       count(DISTINCT p.oid) AS executable_routines
FROM pg_proc p
CROSS JOIN LATERAL aclexplode(coalesce(p.proacl, acldefault('f',p.proowner))) a
WHERE p.pronamespace='public'::regnamespace AND a.privilege_type='EXECUTE'
  AND (a.grantee=0 OR a.grantee IN
       (SELECT oid FROM pg_roles WHERE rolname IN ('anon','authenticated','service_role')))
GROUP BY 1,2,3 ORDER BY 1,2,3;

-- Owner/provider evidence, before and after. No table contents or function bodies.
-- An absent schema produces no rows. Separate provider exceptions from app objects.
WITH clients AS (
  SELECT oid, rolname FROM pg_roles WHERE rolname IN ('anon','authenticated','service_role')
)
SELECT n.nspname, pg_get_userbyid(n.nspowner) AS schema_owner,
       pg_get_userbyid(c.relowner) AS object_owner, c.relkind, a.rolname,
       has_schema_privilege(a.oid,n.oid,'USAGE') AS schema_usage,
       has_schema_privilege(a.oid,n.oid,'CREATE') AS schema_create,
       count(*) AS objects,
       count(*) FILTER (WHERE CASE WHEN c.relkind='S'
         THEN has_sequence_privilege(a.oid,c.oid,'USAGE,SELECT,UPDATE')
         ELSE has_table_privilege(a.oid,c.oid,'TRUNCATE,REFERENCES,TRIGGER') END) AS objects_with_any_control,
       count(*) FILTER (WHERE CASE WHEN c.relkind='S' THEN false
         ELSE has_table_privilege(a.oid,c.oid,'SELECT,INSERT,UPDATE,DELETE') END) AS objects_with_any_dml
FROM pg_namespace n JOIN pg_class c ON n.oid=c.relnamespace CROSS JOIN clients a
WHERE n.nspname IN ('public','auth','storage','realtime','supabase_migrations')
  AND c.relkind IN ('r','p','S')
GROUP BY 1,2,3,4,5,6,7 ORDER BY 1,3,4,5;

-- Explicit grant provenance, including inherited and PUBLIC grants.
WITH targets(name) AS (VALUES
 ('identity_bindings'), ('organization_members'), ('member_roles'),
 ('organizational_assignments'), ('dataset_authorization'), ('resource_grants'),
 ('working_copy_authorization'), ('working_copy_assignments'),
 ('manager_dataset_upload_grants'), ('dataset_change_proposals'))

SELECT t.name, client.role_name, pg_get_userbyid(a.grantor) AS grantor,
       CASE WHEN a.grantee=0 THEN 'PUBLIC' ELSE pg_get_userbyid(a.grantee) END AS granted_to,
       a.is_grantable, c.relrowsecurity, c.relforcerowsecurity
FROM targets t JOIN pg_class c ON c.oid=to_regclass('public.' || t.name)
CROSS JOIN (VALUES ('anon'),('authenticated')) client(role_name)
CROSS JOIN LATERAL aclexplode(COALESCE(c.relacl,acldefault('r',c.relowner))) a
WHERE a.privilege_type='TRUNCATE'
  AND CASE WHEN a.grantee=0 THEN true
           ELSE pg_has_role(client.role_name::name,a.grantee,'USAGE') END
ORDER BY 1,2,3,4;

-- Owner review queue. No function bodies, data or credentials in the output.
SELECT n.nspname, p.oid::regprocedure AS routine, pg_get_userbyid(p.proowner) AS owner,
       has_function_privilege('anon',p.oid,'EXECUTE') AS anon_execute,
       has_function_privilege('authenticated',p.oid,'EXECUTE') AS authenticated_execute
FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
WHERE p.prosecdef AND n.nspname NOT IN ('pg_catalog','information_schema')
ORDER BY 1,2;
