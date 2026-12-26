CREATE TABLE personal_finance.telegram_conversation_memory (
  id bigint GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  owner_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  ciphertext text NOT NULL,
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX telegram_conversation_memory_owner_created ON personal_finance.telegram_conversation_memory(owner_id, created_at DESC, id DESC);
REVOKE ALL ON personal_finance.telegram_conversation_memory FROM PUBLIC, anon, authenticated, service_role;
ALTER TABLE personal_finance.telegram_conversation_memory ENABLE ROW LEVEL SECURITY;
