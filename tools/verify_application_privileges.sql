-- Read-only catalog evidence. Run with an authorized operator connection.
-- No employee data, secrets, function bodies or application rows.
SELECT rolname, rolcanlogin, rolsuper, rolbypassrls, rolinherit,
       ARRAY(SELECT pg_get_userbyid(roleid) FROM pg_auth_members WHERE member=r.oid) AS parents
FROM pg_roles r ORDER BY rolname;

SELECT version FROM public.insightflow_schema_migrations ORDER BY version;

SELECT pg_get_userbyid(defaclrole) AS creator, defaclnamespace::regnamespace AS schema_name,
       defaclobjtype, defaclacl FROM pg_default_acl ORDER BY 1,2,3;

SELECT n.nspname, c.relname, c.relkind, c.relrowsecurity, c.relforcerowsecurity,
       pg_get_userbyid(c.relowner) AS owner, c.relacl, c.reloptions
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname IN ('public','managed_data','excel_handoff','personal_finance','storage')
AND c.relkind IN ('r','p','v','m','S') ORDER BY 1,2;

SELECT schemaname, tablename, policyname, cmd, roles, permissive, qual, with_check
FROM pg_policies WHERE schemaname IN ('public','managed_data','excel_handoff','personal_finance','storage')
ORDER BY 1,2,3;

SELECT p.oid::regprocedure AS routine, pg_get_userbyid(p.proowner) AS owner, p.proacl,
       ARRAY(SELECT setting FROM unnest(p.proconfig) setting WHERE setting LIKE 'search_path=%') AS path,
       has_function_privilege('anon',p.oid,'EXECUTE') AS anon_execute,
       has_function_privilege('authenticated',p.oid,'EXECUTE') AS authenticated_execute
FROM pg_proc p WHERE p.prosecdef ORDER BY 1;

-- Counts include effective inherited privileges. Inspect object ACLs above for attribution.
with clients as (select rolname as role from pg_roles where rolname in ('anon','authenticated','service_role','insightflow_dataset_worker'))
select role, n.nspname as schema_name, c.relkind as kind, privilege,count(*) filter (where
 case when c.relkind='S' then has_sequence_privilege(role,c.oid,privilege)
 else has_table_privilege(role,c.oid,privilege) end) as granted
from pg_class c join pg_namespace n on c.relnamespace=n.oid
 cross join clients
 cross join lateral unnest(case when c.relkind='S' then array['SELECT','USAGE','UPDATE'] else array['SELECT','INSERT','UPDATE','DELETE','TRUNCATE','TRIGGER','REFERENCES'] end) as privilege
where n.nspname in ('public','personal_finance','managed_data','excel_handoff','storage') and c.relkind in ('S','v','m','p','r') group by 1,2,3,4 order by 1,2,3,4;
