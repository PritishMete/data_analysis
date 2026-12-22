-- Independent, opt-in Supabase feature. Never grant Data API access to these tables.
CREATE SCHEMA personal_finance;
REVOKE ALL ON SCHEMA personal_finance FROM PUBLIC, anon, authenticated, service_role;

CREATE TABLE personal_finance.entries (
  owner_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  entry_id uuid NOT NULL,
  occurred date NOT NULL,
  kind text NOT NULL CHECK (kind IN ('expense','income')),
  category text NOT NULL CHECK (length(category) BETWEEN 1 AND 36),
  description text NOT NULL CHECK (length(description) BETWEEN 1 AND 120),
  paise bigint NOT NULL CHECK (paise BETWEEN 1 AND 99999999999),
  revision integer NOT NULL DEFAULT 1 CHECK (revision > 0),
  PRIMARY KEY(owner_id,entry_id)
);
CREATE INDEX expenses_by_month ON personal_finance.entries(owner_id,occurred DESC,entry_id);
CREATE TABLE personal_finance.budgets (
  owner_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  month date NOT NULL CHECK (extract(day from month) = 1),
  paise bigint NOT NULL CHECK (paise BETWEEN 0 AND 99999999999),
  PRIMARY KEY(owner_id,month)
);
CREATE TABLE personal_finance.unlocks (
  owner_id uuid PRIMARY KEY REFERENCES auth.users(id) ON DELETE CASCADE,
  session_key text NOT NULL,
  code_hash text,
  code_expires bigint NOT NULL,
  attempts integer NOT NULL DEFAULT 0,
  grant_hash text,
  grant_expires bigint NOT NULL DEFAULT 0,
  sent_at bigint NOT NULL,
  window_start bigint NOT NULL,
  sends integer NOT NULL
);
REVOKE ALL ON ALL TABLES IN SCHEMA personal_finance FROM PUBLIC, anon, authenticated, service_role;
ALTER TABLE personal_finance.entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE personal_finance.budgets ENABLE ROW LEVEL SECURITY;
ALTER TABLE personal_finance.unlocks ENABLE ROW LEVEL SECURITY;
-- No client policies. Only the existing trusted SQL backend may access data.
