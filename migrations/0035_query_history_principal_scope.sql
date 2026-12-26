-- Durable identity scope for analytical history.
-- The API resolves principal_id from the verified token and workspace.

CREATE TABLE IF NOT EXISTS query_history (
    id BIGSERIAL PRIMARY KEY,
    dataset_id VARCHAR(36),
    organization_id VARCHAR(128),
    schema_hash VARCHAR(64),
    principal_id VARCHAR(128),
    user_query TEXT NOT NULL,
    intent VARCHAR(64),
    generated_sql TEXT,
    python_pipeline JSONB,
    visualization JSONB,
    execution_time_ms DOUBLE PRECISION,
    rows_returned INTEGER,
    success BOOLEAN NOT NULL DEFAULT TRUE,
    error_message TEXT,
    feedback_score INTEGER,
    planner_version VARCHAR(32),
    created_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE query_history
    ADD COLUMN IF NOT EXISTS principal_id TEXT;

CREATE INDEX IF NOT EXISTS idx_query_history_principal_workspace
    ON query_history (principal_id, organization_id, created_at DESC);

ALTER TABLE query_history ENABLE ROW LEVEL SECURITY;

CREATE OR REPLACE FUNCTION private.insightflow_query_history_principal_id()
RETURNS TEXT
LANGUAGE SQL
STABLE
SECURITY DEFINER
SET search_path = ''
AS $$
    SELECT private.insightflow_principal_id()
$$;

REVOKE ALL ON FUNCTION private.insightflow_query_history_principal_id() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.insightflow_query_history_principal_id() TO authenticated;

DROP POLICY IF EXISTS query_history_select_own_workspace ON query_history;
CREATE POLICY query_history_select_own_workspace ON query_history
FOR SELECT TO authenticated
USING (
    principal_id = (SELECT private.insightflow_query_history_principal_id())
    AND EXISTS (
        SELECT 1 FROM public.organization_members m
        WHERE m.principal_id = query_history.principal_id
          AND m.workspace_id = query_history.organization_id
          AND m.status = 'active'
    )
);

DROP POLICY IF EXISTS query_history_insert_own_workspace ON query_history;
CREATE POLICY query_history_insert_own_workspace ON query_history
FOR INSERT TO authenticated
WITH CHECK (
    principal_id = (SELECT private.insightflow_query_history_principal_id())
    AND EXISTS (
        SELECT 1 FROM public.organization_members m
        WHERE m.principal_id = query_history.principal_id
          AND m.workspace_id = query_history.organization_id
          AND m.status = 'active'
    )
);

DROP POLICY IF EXISTS query_history_update_own_workspace ON query_history;
CREATE POLICY query_history_update_own_workspace ON query_history
FOR UPDATE TO authenticated
USING (
    principal_id = (SELECT private.insightflow_query_history_principal_id())
    AND EXISTS (
        SELECT 1 FROM public.organization_members m
        WHERE m.principal_id = query_history.principal_id
          AND m.workspace_id = query_history.organization_id
          AND m.status = 'active'
    )
)
WITH CHECK (
    principal_id = (SELECT private.insightflow_query_history_principal_id())
    AND EXISTS (
        SELECT 1 FROM public.organization_members m
        WHERE m.principal_id = query_history.principal_id
          AND m.workspace_id = query_history.organization_id
          AND m.status = 'active'
    )
);

REVOKE ALL ON TABLE query_history FROM anon;
