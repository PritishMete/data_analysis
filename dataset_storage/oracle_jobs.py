"""Lease a single durable upload job per worker; callers own the DB transaction."""
from uuid import uuid4

from sqlalchemy import text


def claim_job(db, *, max_attempts=3):
    # Reclaim jobs left behind when a worker exits before recording an outcome.
    db.execute(text("""
        UPDATE oracle_dataset_jobs
           SET state='failed', failure_code='attempts_exhausted',
               lease_id=NULL, lease_until=NULL, updated_at=now()
         WHERE state='running' AND lease_until <= now() AND attempts >= :limit
    """), {"limit": max_attempts})
    return db.execute(text("""
        WITH candidate AS (
            SELECT upload_id FROM oracle_dataset_jobs
             WHERE attempts < :limit
               AND ((state='queued' AND available_at <= now())
                 OR (state='running' AND lease_until <= now()))
             ORDER BY available_at, upload_id
             LIMIT 1 FOR UPDATE SKIP LOCKED
        )
        UPDATE oracle_dataset_jobs j
           SET state='running', attempts=attempts+1, lease_id=:lease,
               lease_until=now()+interval '5 minutes', updated_at=now()
          FROM candidate c WHERE c.upload_id=j.upload_id
        RETURNING j.*
    """), {"limit": max_attempts, "lease": uuid4()}).mappings().one_or_none()


def renew_job(db, upload_id, lease_id):
    return db.execute(text("""
        UPDATE oracle_dataset_jobs
           SET lease_until=now()+interval '5 minutes', updated_at=now()
         WHERE upload_id=:id AND lease_id=:lease AND state='running'
           AND lease_until > now()
    """), {"id": upload_id, "lease": lease_id}).rowcount == 1


def finish_job(db, upload_id, lease_id, *, failure_code=None, retry=False, max_attempts=3):
    """Call inside the result-publication transaction and roll back if lease was lost."""
    updated = db.execute(text("""
        UPDATE oracle_dataset_jobs
           SET state=CASE WHEN CAST(:failure AS text) IS NULL THEN 'ready'
                          WHEN :retry AND attempts < :limit THEN 'queued'
                          ELSE 'failed' END,
               failure_code=:failure, lease_id=NULL, lease_until=NULL,
               available_at=now()+interval '30 seconds' * attempts, updated_at=now()
         WHERE upload_id=:id AND lease_id=:lease AND state='running' AND lease_until > now()
    """), {"id": upload_id, "lease": lease_id, "failure": failure_code,
           "retry": retry, "limit": max_attempts}).rowcount
    if updated != 1:
        raise RuntimeError("Upload worker lost its processing lease.")