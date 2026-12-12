-- Server-only processing queue. The reservation supplies tenant and actor scope.
CREATE TABLE oracle_dataset_jobs (
    upload_id uuid PRIMARY KEY REFERENCES oracle_dataset_upload_reservations(upload_id),
    filename text NOT NULL,
    dataset_name text,
    target_dataset_id text,
    confirm_duplicate boolean NOT NULL DEFAULT false,
    state text NOT NULL DEFAULT 'queued' CHECK (state IN ('queued','running','ready','failed')),
    attempts integer NOT NULL DEFAULT 0 CHECK (attempts >= 0),
    available_at timestamptz NOT NULL DEFAULT now(),
    lease_id uuid,
    lease_until timestamptz,
    failure_code text,
    updated_at timestamptz NOT NULL DEFAULT now(),
    CHECK ((state = 'running') = (lease_id IS NOT NULL)),
    CHECK ((lease_id IS NULL) = (lease_until IS NULL))
);
CREATE INDEX oracle_dataset_jobs_pending ON oracle_dataset_jobs (available_at)
    WHERE state = 'queued';
CREATE INDEX oracle_dataset_jobs_expiring ON oracle_dataset_jobs (lease_until)
    WHERE state = 'running';
ALTER TABLE oracle_dataset_jobs ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON oracle_dataset_jobs FROM PUBLIC;
DO $$
BEGIN
    IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'anon') THEN
        REVOKE ALL ON oracle_dataset_jobs FROM anon;
    END IF;
    IF EXISTS (SELECT FROM pg_roles WHERE rolname = 'authenticated') THEN
        REVOKE ALL ON oracle_dataset_jobs FROM authenticated;
    END IF;
END
$$;