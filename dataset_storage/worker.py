"""Process one verified Oracle upload at a time on the storage VM."""
import logging
import os
import time
from urllib.parse import urlsplit
import requests
from tempfile import TemporaryFile

from sqlalchemy import text

from core.db import SessionLocal
from dataset_storage.oracle_jobs import claim, finish
from dataset_storage.oracle_objects import OracleDatasetObjects
from dataset_storage.service import _authorize_upload, _publish_authorized_stream

log = logging.getLogger(__name__)


def process_one(workspace_id):
    with SessionLocal.begin() as db:
        job = claim(db, workspace_id)
    if job is None:
        return False
    upload_id, lease = job["upload_id"], job["lease_token"]
    try:
        with SessionLocal.begin() as db:
            # Hold the job row throughout processing. SKIP LOCKED prevents a second
            # consumer taking an expired lease while this transaction is alive.
            row = db.execute(text('''
                SELECT r.* FROM oracle_dataset_jobs j
                JOIN oracle_dataset_upload_reservations r USING (upload_id)
                WHERE j.upload_id=:id AND j.lease_token=:lease
                  AND j.state='processing' AND r.status='processing' AND r.workspace_id=:workspace
                FOR UPDATE OF j,r
            '''), {"id": upload_id, "lease": lease, "workspace": workspace_id}).mappings().one()
            options = dict(job["publication_options"])
            claims = options.pop("verified_identity")
            read_url = options.pop("object_read_url")
            if claims["uid"] != row["principal_id"]:
                raise ValueError("Reservation identity mismatch")
            scope = _authorize_upload(claims, row["workspace_id"], location_id=row["location_id"])
            if str(scope["organization_id"]) != row["organization_id"]:
                raise ValueError("Reservation organization mismatch")
            # Recover publication committed just before a previous worker exited.
            published = db.execute(text('''
                SELECT v.dataset_id,v.version_id FROM dataset_versions v
                JOIN datasets d ON d.dataset_id=v.dataset_id
                WHERE d.organization_id=:org AND v.storage_object_id=:object
                  AND v.storage_provider='oracle_object_storage' AND v.status='ready'
            '''), {"org":row["organization_id"], "object":str(upload_id)}).mappings().one_or_none()
            if published is None:
                key = OracleDatasetObjects(None, "insightflow-datasets")._object(row["organization_id"], upload_id)
                parsed = urlsplit(read_url)
                expected_host = os.environ["INSIGHTFLOW_OCI_NAMESPACE"] + ".compat.objectstorage.ap-mumbai-1.oraclecloud.com"
                if parsed.scheme != "https" or parsed.netloc != expected_host or parsed.path != "/" + key["Bucket"] + "/" + key["Key"]:
                    raise ValueError("Invalid job object reference")
                with requests.get(read_url, stream=True, allow_redirects=False, timeout=(10, 60)) as response, TemporaryFile() as stream:
                    if response.status_code != 200:
                        raise RuntimeError("Oracle object read failed")
                    size = 0
                    for block in response.iter_content(1024 * 1024):
                        size += len(block)
                        if size > row["reserved_bytes"]:
                            raise ValueError("Object exceeds reservation")
                        stream.write(block)
                    if size != row["reserved_bytes"]:
                        raise ValueError("Object length mismatch")
                    stream.seek(0)
                    result = _publish_authorized_stream(
                        workspace_id=row["workspace_id"], claims=claims, stream=stream,
                        location_id=row["location_id"], verified_oracle_upload_id=str(upload_id),
                        content_type="text/csv", **options,
                    )
                    published = {"dataset_id":result["dataset_id"], "version_id":result["current_version"]}
            db.execute(text('''
                UPDATE oracle_dataset_upload_reservations SET status='ready',
                dataset_id=:dataset_id, version_id=:version_id WHERE upload_id=:id
            '''), {**published, "id":upload_id})
            # The exclusive row lock proves ownership even on lengthy jobs.
            db.execute(text("UPDATE oracle_dataset_jobs SET lease_until=now()+interval '5 minutes' WHERE upload_id=:id"),
                       {"id":upload_id})
            finish(db, upload_id, lease)
    except Exception as exc:
        log.warning("Dataset job attempt failed: %s", type(exc).__name__)
        with SessionLocal.begin() as db:
            finish(db, upload_id, lease, error_code=type(exc).__name__, retry=not isinstance(exc, ValueError))
    return True


def main():
    if not os.environ.get("DATABASE_URL"):
        raise RuntimeError("Worker database connection required")
    logging.basicConfig(level=logging.INFO)
    workspace_id = os.environ['INSIGHTFLOW_WORKER_WORKSPACE_ID'].strip()
    if not workspace_id:
        raise RuntimeError('Worker workspace required')
    while True:
        if not process_one(workspace_id):
            time.sleep(15)


if __name__ == "__main__":
    main()
