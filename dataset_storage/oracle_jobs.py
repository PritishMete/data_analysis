"""Transactional job queue for verified Oracle uploads. Call within a DB transaction."""
import json
from uuid import uuid4

from sqlalchemy import text


PUBLICATION_FIELDS = frozenset({
    "filename", "dataset_name", "dataset_id", "replace_dataset_id", "confirm_duplicate", "verified_identity",
})


def enqueue(db, upload_id, options, *, read_url=None):
    if set(options) - PUBLICATION_FIELDS:
        raise ValueError("Unexpected publication option")
    stored = dict(options)
    if read_url is not None:
        stored['object_read_url'] = read_url
    data = json.dumps(stored)
    db.execute(text("""
        INSERT INTO oracle_dataset_jobs(upload_id, publication_options)
        VALUES (:id, CAST(:options AS jsonb)) ON CONFLICT (upload_id) DO NOTHING
    """), {"id": upload_id, "options": data})
    job = db.execute(text("""
        SELECT state, publication_options FROM oracle_dataset_jobs WHERE upload_id=:id
    """), {"id": upload_id}).mappings().one()
    if {k: v for k, v in job["publication_options"].items() if k != "object_read_url"} != options:
        raise ValueError("Upload was already submitted with different options")
    return job["state"]


def claim(db, workspace_id):
    # A replacement worker can recover a job after the previous lease expires.
    return db.execute(text("""
        WITH candidate AS (
            SELECT q.upload_id FROM oracle_dataset_jobs q
            JOIN oracle_dataset_upload_reservations r USING (upload_id)
            WHERE r.workspace_id=:workspace AND r.status='processing'
              AND ((q.state='queued' AND q.available_at <= now())
                OR (q.state='processing' AND q.lease_until <= now()))
            ORDER BY q.available_at, q.created_at
            LIMIT 1 FOR UPDATE OF q SKIP LOCKED
        )
        UPDATE oracle_dataset_jobs j SET state='processing', attempts=attempts+1,
            lease_token=:token, lease_until=now()+interval '5 minutes', updated_at=now()
        FROM candidate WHERE candidate.upload_id=j.upload_id
        RETURNING j.upload_id, j.lease_token, j.attempts, j.publication_options
    """), {"token": uuid4(), "workspace": workspace_id}).mappings().one_or_none()


def renew(db, upload_id, token):
    return db.execute(text("""
        UPDATE oracle_dataset_jobs SET lease_until=now()+interval '5 minutes', updated_at=now()
        WHERE upload_id=:id AND state='processing' AND lease_token=:token AND lease_until>now()
    """), {"id": upload_id, "token": token}).rowcount == 1


def finish(db, upload_id, token, *, error_code=None, retry=False):
    # On success the caller must publish the dataset in this transaction.
    count = db.execute(text("""
        UPDATE oracle_dataset_jobs SET state=CASE WHEN :ok THEN 'ready'
            WHEN :retry AND attempts<3 THEN 'queued' ELSE 'failed' END,
            available_at=now()+interval '30 seconds', lease_token=NULL, lease_until=NULL,
            updated_at=now(), error_code=:error
        WHERE upload_id=:id AND state='processing' AND lease_token=:token AND lease_until>now()
    """), {"id": upload_id, "token": token, "ok": error_code is None,
           "retry": retry, "error": error_code}).rowcount
    if count != 1:
        raise RuntimeError("Upload processing lease expired")
