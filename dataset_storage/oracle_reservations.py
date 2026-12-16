"""Reserve capacity for a signed upload using trusted server-side scope."""

import logging
import os
import uuid

from sqlalchemy import text

logger = logging.getLogger(__name__)


def cleanup_expired_uploads(db, objects):
    """Release capacity only after Oracle confirms an expired upload is absent."""
    released = 0
    with db.begin():
        rows = db.execute(text("""
            SELECT upload_id, organization_id, multipart_id
            FROM oracle_dataset_upload_reservations
            WHERE status = 'reserved'
              AND expires_at <= now()
              AND created_at <= now() - interval '2 hours'
            ORDER BY expires_at
            LIMIT 10
            FOR UPDATE SKIP LOCKED
        """)).mappings().all()
        for row in rows:
            try:
                absent = objects.cleanup_upload(
                    str(row["organization_id"]), row["upload_id"], row["multipart_id"]
                )
            except Exception:
                logger.warning("oracle_expired_upload_cleanup_failed")
                continue
            if absent:
                db.execute(text("""
                    UPDATE oracle_dataset_upload_reservations
                    SET status='released'
                    WHERE upload_id=CAST(:id AS uuid) AND status='reserved'
                """), {"id": str(row["upload_id"])})
                released += 1
    return released


def reserve_upload(db, *, organization_id, workspace_id, principal_id, location_id, size):
    if type(size) is not int or not 0 < size <= 500 * 1024 * 1024:
        raise ValueError("A dataset must contain between one byte and 500 MiB.")
    # Operations must allocate this allowance from the account's remaining free
    # capacity after accounting for objects outside the reservation ledger.
    budget = int(os.environ.get("INSIGHTFLOW_OCI_UPLOAD_BUDGET_BYTES", "0"))
    if budget <= 0:
        raise RuntimeError("Oracle upload capacity has not been configured.")
    upload_id = str(uuid.uuid4())
    with db.begin():
        db.execute(text("SELECT pg_advisory_xact_lock(1256634, 6543)"))
        # Keep all unconfirmed storage charged to the budget until cleanup succeeds.
        used = db.execute(text("""
            SELECT COALESCE(SUM(reserved_bytes), 0)
            FROM oracle_dataset_upload_reservations WHERE status <> 'released'
        """)).scalar_one()
        if used + size > budget:
            raise ValueError("The available dataset storage allowance has been reached.")
        db.execute(text("""
            INSERT INTO oracle_dataset_upload_reservations
                (upload_id, organization_id, workspace_id, principal_id, location_id,
                 reserved_bytes, expires_at)
            VALUES (CAST(:upload_id AS uuid), :org, :workspace, :principal, :location,
                    :size, now() + interval '2 hours')
        """), dict(upload_id=upload_id, org=organization_id, workspace=workspace_id,
                   principal=principal_id, location=location_id, size=size))
    return upload_id
