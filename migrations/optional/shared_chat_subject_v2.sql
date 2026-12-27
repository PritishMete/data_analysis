-- Optional upgrade. Never guess the original subject of an older connection.
ALTER TABLE private.chat_links
    ADD COLUMN IF NOT EXISTS subject_id text,
    ADD COLUMN IF NOT EXISTS revoked boolean NOT NULL DEFAULT false;
UPDATE private.chat_links SET binding=NULL, challenge=NULL, candidate=NULL, proof=NULL, expires=NULL
WHERE subject_id IS NULL;
ALTER TABLE private.chat_links ADD CONSTRAINT chat_link_subject_required CHECK (
    (binding IS NULL AND challenge IS NULL AND candidate IS NULL AND proof IS NULL)
    OR (subject_id IS NOT NULL AND length(subject_id)>0)
);
CREATE INDEX chat_links_subject ON private.chat_links(subject_id);
REVOKE ALL ON private.chat_links FROM PUBLIC, anon, authenticated;
ALTER TABLE private.chat_links ENABLE ROW LEVEL SECURITY;

-- Maintain a denial marker even after reactivation. Keep the sender tag so a stale
-- /ask is denied rather than silently routed to an unrelated standalone chat.
CREATE FUNCTION private.invalidate_chat_link() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
    IF TG_TABLE_NAME = 'identity_bindings' THEN
        IF OLD.provider = 'supabase' THEN
            UPDATE private.chat_links SET revoked=true
            WHERE subject_id=OLD.provider_subject AND principal_id=OLD.principal_id;
        END IF;
    ELSIF TG_TABLE_NAME = 'organization_members' THEN
        UPDATE private.chat_links SET revoked=true
        WHERE principal_id=OLD.principal_id AND workspace_id=OLD.workspace_id;
    ELSIF TG_TABLE_NAME = 'workspaces' THEN
        UPDATE private.chat_links SET revoked=true WHERE workspace_id=OLD.workspace_id;
    ELSIF TG_TABLE_NAME = 'users' THEN
        UPDATE private.chat_links SET revoked=true WHERE subject_id=OLD.id::text;
    END IF;
    RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION private.invalidate_chat_link() FROM PUBLIC, anon, authenticated;

CREATE TRIGGER chat_identity_removed AFTER DELETE ON public.identity_bindings
FOR EACH ROW EXECUTE FUNCTION private.invalidate_chat_link();
CREATE TRIGGER chat_identity_changed AFTER UPDATE ON public.identity_bindings
FOR EACH ROW WHEN ((OLD.status, OLD.provider, OLD.provider_subject, OLD.principal_id)
 IS DISTINCT FROM (NEW.status, NEW.provider, NEW.provider_subject, NEW.principal_id))
EXECUTE FUNCTION private.invalidate_chat_link();
CREATE TRIGGER chat_member_removed AFTER DELETE ON public.organization_members
FOR EACH ROW EXECUTE FUNCTION private.invalidate_chat_link();
CREATE TRIGGER chat_member_changed AFTER UPDATE ON public.organization_members
FOR EACH ROW WHEN ((OLD.status, OLD.workspace_id, OLD.principal_id, OLD.organization_id)
 IS DISTINCT FROM (NEW.status, NEW.workspace_id, NEW.principal_id, NEW.organization_id))
EXECUTE FUNCTION private.invalidate_chat_link();
CREATE TRIGGER chat_workspace_removed AFTER DELETE ON public.workspaces
FOR EACH ROW EXECUTE FUNCTION private.invalidate_chat_link();
CREATE TRIGGER chat_workspace_changed AFTER UPDATE ON public.workspaces
FOR EACH ROW WHEN ((OLD.workspace_id, OLD.organization_id, OLD.status)
 IS DISTINCT FROM (NEW.workspace_id, NEW.organization_id, NEW.status))
EXECUTE FUNCTION private.invalidate_chat_link();
CREATE TRIGGER chat_user_removed AFTER DELETE ON auth.users
FOR EACH ROW EXECUTE FUNCTION private.invalidate_chat_link();
CREATE TRIGGER chat_user_changed AFTER UPDATE ON auth.users
FOR EACH ROW WHEN ((OLD.id, OLD.deleted_at, OLD.banned_until, OLD.email_confirmed_at)
 IS DISTINCT FROM (NEW.id, NEW.deleted_at, NEW.banned_until, NEW.email_confirmed_at))
EXECUTE FUNCTION private.invalidate_chat_link();
