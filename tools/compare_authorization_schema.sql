-- Compare this result by relation against a clean, migrated disposable DB.
-- Catalog expressions only. No application data or history writes.
SELECT c.relname AS relation,
 coalesce((SELECT string_agg(a.attname||':'||format_type(a.atttypid,a.atttypmod)||':'||a.attnotnull::text||':'||coalesce(pg_get_expr(d.adbin,d.adrelid),''),'|' ORDER BY a.attname)
 FROM pg_attribute a LEFT JOIN pg_attrdef d ON d.adrelid=a.attrelid AND d.adnum=a.attnum
 WHERE a.attrelid=c.oid AND a.attnum>0 AND NOT a.attisdropped),'') AS columns,
 coalesce((SELECT string_agg(pg_get_constraintdef(oid),'|' ORDER BY pg_get_constraintdef(oid)) FROM pg_constraint WHERE conrelid=c.oid AND contype IN ('p','u','c','f','x')),'') AS constraints,
 coalesce((SELECT string_agg(indexdef,'|' ORDER BY indexname) FROM pg_indexes WHERE schemaname='public' AND tablename=c.relname),'') AS indexes,
 c.relrowsecurity AS rls
FROM pg_class c WHERE c.relnamespace='public'::regnamespace
 AND c.relname IN ('diagnostic_events','diagnostic_sessions','diagnostic_support_admins','insightflow_company_admins','insightflow_company_admin_audit','platform_backend_events','oracle_dataset_upload_reservations','email_notification_opt_outs')
ORDER BY 1;
