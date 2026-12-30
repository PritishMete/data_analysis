-- Optional restricted backend. Install only as a trusted migration owner.
-- Provision the non-login group and independent signing material separately.
CREATE TABLE private.chat_verifier (
    singleton boolean PRIMARY KEY CHECK (singleton),
    signing_key bytea NOT NULL CHECK (octet_length(signing_key)=32)
);
ALTER TABLE private.chat_verifier ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.chat_verifier FROM PUBLIC, anon, authenticated, service_role, insightflow_chat_executor;

-- No direct client or backend grant. Mirror the live role checks in authorization_context.
CREATE FUNCTION private.chat_allowed(p text, w text, s text)
 RETURNS boolean
 LANGUAGE sql
 STABLE
 SET search_path TO ''
AS $function$
 SELECT EXISTS (
   SELECT 1 FROM auth.users u
   JOIN public.identity_bindings b ON b.provider='supabase' AND b.provider_subject=u.id::text
   JOIN public.principals pr ON pr.principal_id=b.principal_id
   JOIN public.organization_members m ON m.principal_id=b.principal_id
   JOIN public.workspaces ws ON ws.workspace_id=m.workspace_id AND ws.organization_id=m.organization_id
   JOIN public.organizations o ON o.organization_id=m.organization_id
   JOIN public.member_roles mr ON mr.organization_id=o.organization_id AND mr.principal_id=m.principal_id
   JOIN public.role_permissions rp ON rp.role_id=mr.role_id AND rp.permission_id='analysis.run'
   JOIN public.organizational_assignments a ON a.organization_id=o.organization_id
     AND a.principal_id=m.principal_id AND a.role_id=mr.role_id
   WHERE b.provider_subject=s AND b.principal_id=p AND ws.workspace_id=w
     AND u.email_confirmed_at IS NOT NULL AND u.deleted_at IS NULL
     AND (u.banned_until IS NULL OR u.banned_until<=pg_catalog.clock_timestamp())
     AND b.status='active' AND m.status='active' AND o.status='active'
     AND ws.status='active' AND a.status='active'
     AND (mr.role_id='organization_owner' OR (
       EXISTS(SELECT 1 FROM public.locations l WHERE l.organization_id=o.organization_id
              AND l.location_id=a.location_id AND l.status='active')
       AND (a.section_id IS NULL OR EXISTS(SELECT 1 FROM public.sections sec
            WHERE sec.organization_id=o.organization_id AND sec.location_id=a.location_id
              AND sec.section_id=a.section_id AND sec.status='active'))))
 )
$function$;
REVOKE ALL ON FUNCTION private.chat_allowed(text,text,text)
 FROM PUBLIC, anon, authenticated, service_role, insightflow_chat_executor;

-- The trusted backend signs the entire call including the current transaction ID.
CREATE FUNCTION private.chat_request(body text, signature bytea)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
DECLARE
    j jsonb;
    op text;
    p text;
    w text;
    s text;
    tag text;
    k text;
    entry record;
    n bigint;
    payload bytea;
BEGIN
    IF signature IS NULL OR NOT EXISTS (
        SELECT 1 FROM private.chat_verifier
        WHERE extensions.hmac(pg_catalog.convert_to(body,'UTF8'),signing_key,'sha256')=signature
    ) THEN RETURN NULL; END IF;
    j := body::jsonb;
    IF j->>'tx' IS DISTINCT FROM pg_catalog.pg_current_xact_id()::text THEN RETURN NULL; END IF;
    op := j->>'op';
    tag := j->>'tag';
    IF op='lookup' THEN
        SELECT * INTO entry FROM private.chat_links WHERE binding=tag;
        IF NOT FOUND THEN RETURN '[]'::jsonb; END IF;
        -- Only routing metadata. Even a revoked tag must not fall back to standalone chat.
        RETURN jsonb_build_array(entry.principal_id,entry.workspace_id,entry.subject_id,entry.generation);
    END IF;
    IF op='candidate' THEN
        SELECT * INTO entry FROM private.chat_links WHERE challenge=j->>'challenge'
          AND binding IS NULL AND NOT revoked AND expires>extract(epoch from clock_timestamp())
          FOR UPDATE;
        IF NOT FOUND OR tag IS NULL OR NOT private.chat_allowed(entry.principal_id,entry.workspace_id,entry.subject_id)
        THEN RETURN 'false'::jsonb; END IF;
        UPDATE private.chat_links SET challenge=NULL,candidate=tag,proof=j->>'proof'
          WHERE challenge=j->>'challenge';
        RETURN 'true'::jsonb;
    END IF;
    p := j->>'p'; w := j->>'w'; s := j->>'subject';
    IF op='authorize' AND tag IS NULL THEN
        IF NOT private.chat_allowed(p,w,s) THEN RETURN NULL; END IF;
        INSERT INTO private.chat_links(principal_id,workspace_id,subject_id) VALUES(p,w,s)
            ON CONFLICT DO NOTHING;
    END IF;
    SELECT * INTO entry FROM private.chat_links
      WHERE principal_id=p AND workspace_id=w AND subject_id=s FOR UPDATE;
    IF NOT FOUND OR (tag IS NOT NULL AND (entry.binding IS DISTINCT FROM tag OR entry.revoked))
       OR NOT private.chat_allowed(p,w,s) THEN RETURN NULL; END IF;
    IF op='authorize' THEN RETURN to_jsonb(entry); END IF;
    IF op='challenge' AND tag IS NULL AND (entry.binding IS NULL OR entry.revoked) THEN
        UPDATE private.chat_links SET binding=NULL,revoked=false,candidate=NULL,proof=NULL,
          challenge=j->>'challenge',expires=extract(epoch FROM clock_timestamp())::bigint+300
          WHERE principal_id=p AND workspace_id=w AND subject_id=s;
    ELSIF op='confirm' AND tag IS NULL AND entry.binding IS NULL AND NOT entry.revoked
          AND entry.candidate IS NOT NULL AND entry.proof=j->>'proof'
          AND entry.expires>extract(epoch from clock_timestamp()) THEN
        UPDATE private.chat_links SET binding=candidate,candidate=NULL,proof=NULL,challenge=NULL,expires=NULL
          WHERE principal_id=p AND workspace_id=w AND subject_id=s;
        UPDATE private.chat_links SET candidate=NULL,proof=NULL,challenge=NULL,expires=NULL
          WHERE candidate=entry.candidate;
    ELSIF op='unlink' THEN
        UPDATE private.chat_links SET binding=NULL,revoked=false,candidate=NULL,proof=NULL,challenge=NULL,expires=NULL
          WHERE principal_id=p AND workspace_id=w AND subject_id=s;
    ELSIF op='rate' AND tag IS NULL THEN
        n := floor(extract(epoch FROM clock_timestamp())/60)::bigint*60;
        INSERT INTO public.api_rate_limit_buckets AS b(bucket_key,window_start,request_count)
          VALUES('tg:nim:'||(j->>'bucket'),n,1) ON CONFLICT(bucket_key) DO UPDATE
          SET request_count=CASE WHEN b.window_start=n THEN b.request_count+1 ELSE 1 END,window_start=n
          RETURNING request_count INTO n;
        RETURN to_jsonb(n);
    ELSIF op IN ('read','write') THEN
        -- Reproduce Python's JSON array for the canonical owner tuple.
        IF (j->>'owner')::jsonb IS DISTINCT FROM jsonb_build_array('shared-v2',p,w,s)
        THEN RETURN NULL; END IF;
        k := 'shared:'||encode(sha256(convert_to(j->>'owner','UTF8')),'hex');
        IF op='read' THEN
            SELECT summary_ciphertext INTO payload FROM public.conversation_memory
              WHERE principal_id=k AND workspace_id='shared:v1' AND intent_label='shared-v1';
            RETURN jsonb_build_object('blob',encode(payload,'hex'));
        END IF;
        payload := decode(j->>'blob','hex');
        IF payload IS NULL OR octet_length(payload)<28 THEN RETURN NULL; END IF;
        DELETE FROM public.conversation_memory
          WHERE principal_id=k AND workspace_id='shared:v1' AND intent_label='shared-v1';
        INSERT INTO public.conversation_memory(principal_id,workspace_id,intent_label,summary_ciphertext)
          VALUES(k,'shared:v1','shared-v1',payload);
    ELSE RETURN NULL;
    END IF;
    RETURN 'true'::jsonb;
END;
$function$;
REVOKE ALL ON FUNCTION private.chat_request(text,bytea) FROM PUBLIC, anon, authenticated, service_role;
GRANT USAGE ON SCHEMA private TO insightflow_chat_executor;
GRANT EXECUTE ON FUNCTION private.chat_request(text,bytea) TO insightflow_chat_executor;
