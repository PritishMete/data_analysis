-- One server-paired private chat. A changed identity requires a reviewed rebind.
CREATE TABLE personal_finance.telegram_access (
  singleton boolean PRIMARY KEY CHECK (singleton),
  owner_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  binding text NOT NULL,
  sent_at bigint NOT NULL DEFAULT 0,
  window_start bigint NOT NULL DEFAULT 0,
  sends integer NOT NULL DEFAULT 0,
  attempts integer NOT NULL DEFAULT 0,
  code_hash text,
  grant_expires bigint NOT NULL DEFAULT 0,
  draft text
);
REVOKE ALL ON personal_finance.telegram_access FROM PUBLIC, anon, authenticated, service_role;
ALTER TABLE personal_finance.telegram_access ENABLE ROW LEVEL SECURITY;
