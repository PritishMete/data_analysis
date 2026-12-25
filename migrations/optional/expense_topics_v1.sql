-- Private topic names and chat shortcuts. No global command registration.
CREATE TABLE personal_finance.topics (
    owner_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
    name text NOT NULL CHECK (length(name) BETWEEN 1 AND 24),
    shortcut text NOT NULL CHECK (length(shortcut) BETWEEN 1 AND 32),
    PRIMARY KEY (owner_id, name),
    UNIQUE (owner_id, shortcut)
);
REVOKE ALL ON personal_finance.topics FROM PUBLIC, anon, authenticated, service_role;
ALTER TABLE personal_finance.topics ENABLE ROW LEVEL SECURITY;
