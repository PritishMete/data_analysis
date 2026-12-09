-- Metadata only. Count every reservation until the object is confirmed absent
-- or deleted, including expired upload links and failed finalization attempts.
CREATE TABLE IF NOT EXISTS oracle_dataset_upload_reservations (
    upload_id UUID PRIMARY KEY,
    organization_id TEXT NOT NULL,
    workspace_id TEXT NOT NULL,
    principal_id TEXT NOT NULL,
    location_id TEXT NOT NULL,
    reserved_bytes BIGINT NOT NULL CHECK (reserved_bytes BETWEEN 1 AND 104857600),
    status TEXT NOT NULL DEFAULT 'reserved'
        CHECK (status IN ('reserved', 'processing', 'ready', 'released')),
    expires_at TIMESTAMPTZ NOT NULL,
    created_at TIMESTAMPTZ NOT NULL DEFAULT now(),
    dataset_id TEXT,
    version_id TEXT
);

ALTER TABLE oracle_dataset_upload_reservations ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE oracle_dataset_upload_reservations FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE ALL ON oracle_dataset_upload_reservations FROM anon;
    END IF;
    IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE ALL ON oracle_dataset_upload_reservations FROM authenticated;
    END IF;
END
$$;

ALTER TABLE oracle_dataset_upload_reservations ADD COLUMN IF NOT EXISTS multipart_id TEXT;
