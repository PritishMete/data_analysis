-- Leave legacy ciphertext untouched. Unattributed rows can never match an authenticated subject.
ALTER TABLE private.chat_links DROP CONSTRAINT chat_links_pkey,
    ADD COLUMN generation bigint NOT NULL DEFAULT 0,
    ADD CONSTRAINT chat_owner UNIQUE (principal_id, workspace_id, subject_id);
UPDATE private.chat_links SET revoked=true, candidate=NULL, proof=NULL, challenge=NULL, expires=NULL;
CREATE INDEX chat_links_workspace ON private.chat_links(workspace_id, principal_id);

-- Serialize revocations with short private-row transactions. No application
-- UPDATE privilege on auth.users or the public authorization tables is needed.
CREATE FUNCTION private.chat_generation() RETURNS trigger
LANGUAGE plpgsql SET search_path = '' AS $$
BEGIN
    NEW.generation := OLD.generation + 1;
    RETURN NEW;
END;
$$;
REVOKE ALL ON FUNCTION private.chat_generation() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER chat_generation BEFORE UPDATE ON private.chat_links
FOR EACH ROW EXECUTE FUNCTION private.chat_generation();

CREATE FUNCTION private.invalidate_chat_authority() RETURNS trigger
LANGUAGE plpgsql SECURITY DEFINER SET search_path = '' AS $$
BEGIN
    IF TG_TABLE_SCHEMA <> 'public' THEN
        RAISE EXCEPTION 'Unexpected authorization source';
    END IF;
    IF TG_TABLE_NAME = 'organizations' THEN
        UPDATE private.chat_links c SET revoked=true
        FROM public.workspaces w
        WHERE w.organization_id=OLD.organization_id AND c.workspace_id=w.workspace_id;
    ELSIF TG_TABLE_NAME IN ('member_roles','organizational_assignments') THEN
        UPDATE private.chat_links c SET revoked=true
        FROM public.workspaces w
        WHERE w.organization_id=OLD.organization_id AND c.workspace_id=w.workspace_id
          AND c.principal_id=OLD.principal_id;
    ELSIF TG_TABLE_NAME = 'role_permissions' THEN
        IF OLD.permission_id='analysis.run' THEN
            UPDATE private.chat_links c SET revoked=true
            FROM public.workspaces w JOIN public.member_roles mr USING (organization_id)
            WHERE mr.role_id=OLD.role_id AND c.workspace_id=w.workspace_id
              AND c.principal_id=mr.principal_id;
        END IF;
    ELSIF TG_TABLE_NAME IN ('locations','sections') THEN
        UPDATE private.chat_links c SET revoked=true
        FROM public.workspaces w JOIN public.organizational_assignments a USING (organization_id)
        WHERE w.organization_id=OLD.organization_id AND c.workspace_id=w.workspace_id
          AND c.principal_id=a.principal_id
          AND CASE WHEN TG_TABLE_NAME='locations' THEN a.location_id=to_jsonb(OLD)->>'location_id'
                   ELSE a.section_id=to_jsonb(OLD)->>'section_id' END;
    END IF;
    RETURN NULL;
END;
$$;
REVOKE ALL ON FUNCTION private.invalidate_chat_authority() FROM PUBLIC, anon, authenticated;
CREATE TRIGGER chat_org_revoke AFTER DELETE OR UPDATE OF status,organization_id ON public.organizations
FOR EACH ROW EXECUTE FUNCTION private.invalidate_chat_authority();
CREATE TRIGGER chat_assignment_revoke AFTER DELETE OR UPDATE OF status,role_id,organization_id,principal_id,location_id,section_id
ON public.organizational_assignments FOR EACH ROW EXECUTE FUNCTION private.invalidate_chat_authority();
CREATE TRIGGER chat_role_revoke AFTER DELETE OR UPDATE ON public.member_roles
FOR EACH ROW EXECUTE FUNCTION private.invalidate_chat_authority();
CREATE TRIGGER chat_permission_revoke AFTER DELETE OR UPDATE ON public.role_permissions
FOR EACH ROW EXECUTE FUNCTION private.invalidate_chat_authority();
CREATE TRIGGER chat_location_revoke AFTER DELETE OR UPDATE OF status,organization_id,location_id ON public.locations
FOR EACH ROW EXECUTE FUNCTION private.invalidate_chat_authority();
CREATE TRIGGER chat_section_revoke AFTER DELETE OR UPDATE OF status,organization_id,section_id ON public.sections
FOR EACH ROW EXECUTE FUNCTION private.invalidate_chat_authority();
