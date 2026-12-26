-- Nullable for compatibility with previous writers. Do not infer missing issuers.
ALTER TABLE delegations
    ADD COLUMN IF NOT EXISTS issuer_principal_id text,
    ADD COLUMN IF NOT EXISTS issuer_assignment_id text,
    ADD COLUMN IF NOT EXISTS lead_assignment_id text,
    ADD COLUMN IF NOT EXISTS scope_location_id text,
    ADD COLUMN IF NOT EXISTS scope_section_id text;

ALTER TABLE delegations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE delegations FROM PUBLIC, anon, authenticated;

-- Null preserves the lifetime of previously issued resource grants.
ALTER TABLE resource_grants ADD COLUMN IF NOT EXISTS expires_at timestamptz;
ALTER TABLE resource_grants ENABLE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS current_resource_grant ON resource_grants;
CREATE POLICY current_resource_grant ON resource_grants AS RESTRICTIVE
FOR SELECT TO authenticated USING (
    principal_id = (SELECT private.insightflow_principal_id())
    AND (expires_at IS NULL OR expires_at > statement_timestamp())
    AND EXISTS (
        SELECT 1 FROM organization_members m
        JOIN workspaces w ON w.workspace_id=m.workspace_id AND w.organization_id=m.organization_id
        JOIN organizations o ON o.organization_id=m.organization_id
        WHERE m.organization_id=resource_grants.organization_id
          AND m.principal_id=resource_grants.principal_id
          AND m.status='active' AND o.status='active' AND w.status='active'
    )
);

-- Archive access is backend only, even alongside permissive policies for other buckets.
DROP POLICY IF EXISTS managed_archive_backend_only ON storage.objects;
CREATE POLICY managed_archive_backend_only ON storage.objects AS RESTRICTIVE
FOR ALL TO anon, authenticated
USING (bucket_id <> 'managed-datasets')
WITH CHECK (bucket_id <> 'managed-datasets');
