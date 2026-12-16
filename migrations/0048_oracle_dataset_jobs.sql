-- One durable job per authorized upload. Never persist bearer credentials.
CREATE TABLE oracle_dataset_jobs (
    upload_id uuid PRIMARY KEY REFERENCES oracle_dataset_upload_reservations(upload_id),
    state text NOT NULL DEFAULT 'queued' CHECK (state IN ('queued','processing','ready','failed')),
    publication_options jsonb NOT NULL DEFAULT '{}'::jsonb,
    attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    available_at timestamptz NOT NULL DEFAULT now(),
    lease_token uuid,
    lease_until timestamptz,
    error_code text,
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK ((state = 'processing') = (lease_token IS NOT NULL)),
    CHECK ((state = 'processing') = (lease_until IS NOT NULL))
);
ALTER TABLE oracle_dataset_jobs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON oracle_dataset_jobs FROM PUBLIC, anon, authenticated;
CREATE INDEX oracle_dataset_jobs_pending ON oracle_dataset_jobs (available_at, created_at) WHERE state = 'queued';
CREATE INDEX oracle_dataset_jobs_expiring ON oracle_dataset_jobs (lease_until) WHERE state = 'processing';
