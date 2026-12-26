-- Read-only before and after artifact. Save results for independent comparison.
SELECT n.nspname, c.relname, c.relkind, pg_get_userbyid(c.relowner) AS owner,
       c.relrowsecurity, c.relforcerowsecurity, c.oid AS object_id,
       c.relacl, (SELECT count(*) FROM pg_policy WHERE polrelid=c.oid) AS policies
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relkind IN ('r','p','S','v','m') ORDER BY 2;

SELECT c.relname, a.attname, a.attacl FROM pg_attribute a JOIN pg_class c ON c.oid=a.attrelid
WHERE c.relnamespace='public'::regnamespace AND a.attacl IS NOT NULL ORDER BY 1,2;

SELECT r.rolname, c.relname, p.privilege
FROM pg_roles r CROSS JOIN pg_class c
CROSS JOIN LATERAL unnest(CASE WHEN c.relkind='S' THEN ARRAY['SELECT','USAGE','UPDATE']
  ELSE ARRAY['SELECT','INSERT','UPDATE','DELETE','REFERENCES','TRIGGER','TRUNCATE'] ||
       CASE WHEN current_setting('server_version_num')::int>=170000 THEN ARRAY['MAINTAIN']
            ELSE ARRAY[]::text[] END END) p(privilege)
WHERE c.relnamespace='public'::regnamespace AND c.relkind IN ('r','p','S','v','m')
AND r.rolname IN ('anon','authenticated','service_role','insightflow_dataset_worker')
AND CASE WHEN c.relkind='S' THEN has_sequence_privilege(r.oid,c.oid,p.privilege)
         ELSE has_table_privilege(r.oid,c.oid,p.privilege) END
ORDER BY 1,2,3;

SELECT schemaname,tablename,policyname,permissive,roles,cmd
FROM pg_policies WHERE schemaname='public' ORDER BY 2,3;

SELECT p.polrelid::regclass AS policy_table, p.polname, d.refobjid::regclass AS referenced_table
FROM pg_policy p JOIN pg_depend d ON d.classid='pg_policy'::regclass AND d.objid=p.oid
 AND d.refclassid='pg_class'::regclass
JOIN pg_class c ON c.oid=d.refobjid
WHERE c.relnamespace='public'::regnamespace AND d.refobjid<>p.polrelid
 AND p.polroles && ARRAY[0::oid,'anon'::regrole::oid,'authenticated'::regrole::oid]
GROUP BY 1,2,3 ORDER BY 1,2,3;
