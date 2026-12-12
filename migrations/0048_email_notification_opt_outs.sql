-- Account-scoped opt-out of optional notification email, without storing email addresses or link tokens.
CREATE TABLE IF NOT EXISTS public.email_notification_opt_outs (
    recipient_digest VARCHAR(64) PRIMARY KEY CHECK (recipient_digest ~ '^[0-9a-f]{64}$'),
    unsubscribed_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

ALTER TABLE public.email_notification_opt_outs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE public.email_notification_opt_outs FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE ALL ON TABLE public.email_notification_opt_outs FROM anon;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE ALL ON TABLE public.email_notification_opt_outs FROM authenticated;
    END IF;
END
$$;
