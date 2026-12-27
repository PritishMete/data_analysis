-- Run only through the reviewed optional migration runner.
CREATE TABLE private.chat_links (
    principal_id text NOT NULL,
    workspace_id text NOT NULL,
    subject_id text,
    revoked boolean NOT NULL DEFAULT false,
    binding text UNIQUE,
    challenge text UNIQUE,
    candidate text,
    proof text,
    expires bigint,
    PRIMARY KEY (principal_id, workspace_id)
);
ALTER TABLE private.chat_links ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON private.chat_links FROM PUBLIC, anon, authenticated;
