-- Encrypted, user-scoped conversation summaries.
-- Plaintext conversation content must never be stored in this table. The
-- trusted backend encrypts summary_ciphertext before INSERT and keeps the key
-- outside PostgreSQL.

CREATE TABLE IF NOT EXISTS conversation_memory (
    id BIGSERIAL PRIMARY KEY,
    principal_id VARCHAR(128) NOT NULL,
    workspace_id VARCHAR(128) NOT NULL,
    intent_label VARCHAR(64) NOT NULL,
    summary_ciphertext BYTEA NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    CHECK (octet_length(summary_ciphertext) > 0)
);

CREATE INDEX IF NOT EXISTS idx_conversation_memory_scope
    ON conversation_memory (principal_id, workspace_id, created_at DESC);

ALTER TABLE conversation_memory ENABLE ROW LEVEL SECURITY;

DROP POLICY IF EXISTS conversation_memory_select_own_scope ON conversation_memory;
CREATE POLICY conversation_memory_select_own_scope ON conversation_memory
FOR SELECT TO authenticated
USING (
    principal_id = (SELECT private.insightflow_principal_id())
    AND EXISTS (
        SELECT 1 FROM public.organization_members m
        WHERE m.principal_id = conversation_memory.principal_id
          AND m.workspace_id = conversation_memory.workspace_id
          AND m.status = 'active'
    )
);

DROP POLICY IF EXISTS conversation_memory_insert_own_scope ON conversation_memory;
CREATE POLICY conversation_memory_insert_own_scope ON conversation_memory
FOR INSERT TO authenticated
WITH CHECK (
    principal_id = (SELECT private.insightflow_principal_id())
    AND EXISTS (
        SELECT 1 FROM public.organization_members m
        WHERE m.principal_id = conversation_memory.principal_id
          AND m.workspace_id = conversation_memory.workspace_id
          AND m.status = 'active'
    )
);

DROP POLICY IF EXISTS conversation_memory_delete_own_scope ON conversation_memory;
CREATE POLICY conversation_memory_delete_own_scope ON conversation_memory
FOR DELETE TO authenticated
USING (principal_id = (SELECT private.insightflow_principal_id()));

CREATE OR REPLACE FUNCTION private.insightflow_trim_conversation_memory()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private
AS $$
BEGIN
    DELETE FROM public.conversation_memory old_rows
    WHERE old_rows.id IN (
        SELECT id
        FROM public.conversation_memory
        WHERE principal_id = NEW.principal_id
          AND workspace_id = NEW.workspace_id
        ORDER BY created_at DESC, id DESC
        OFFSET 100
    );
    RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS conversation_memory_keep_latest_100 ON conversation_memory;
CREATE TRIGGER conversation_memory_keep_latest_100
AFTER INSERT ON conversation_memory
FOR EACH ROW EXECUTE FUNCTION private.insightflow_trim_conversation_memory();

REVOKE ALL ON TABLE conversation_memory FROM anon;
REVOKE ALL ON FUNCTION private.insightflow_trim_conversation_memory() FROM PUBLIC;
