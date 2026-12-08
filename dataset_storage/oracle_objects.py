"""Server-side signing helpers for the OCI S3 compatibility endpoint."""

import os
import re
from uuid import UUID


class OracleDatasetObjects:
    def __init__(self, client, bucket):
        self.client = client
        self.bucket = bucket

    @classmethod
    def from_environment(cls):
        import boto3
        from botocore.config import Config

        namespace = os.environ["INSIGHTFLOW_OCI_NAMESPACE"]
        if not re.fullmatch(r"[a-z0-9-]+", namespace):
            raise ValueError("Invalid Object Storage namespace.")
        region = "ap-mumbai-1"
        client = boto3.client(
            "s3",
            region_name=region,
            endpoint_url=f"https://{namespace}.compat.objectstorage.{region}.oraclecloud.com",
            aws_access_key_id=os.environ["INSIGHTFLOW_OCI_ACCESS_KEY_ID"],
            aws_secret_access_key=os.environ["INSIGHTFLOW_OCI_SECRET_ACCESS_KEY"],
            config=Config(signature_version="s3v4", s3={"addressing_style": "path"}),
        )
        return cls(client, "insightflow-datasets")

    def _object(self, organization_id, upload_id):
        if not re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_.:-]{0,127}", organization_id):
            raise ValueError("Invalid organization identifier.")
        key = f"organizations/{organization_id}/uploads/{UUID(str(upload_id))}/original.csv"
        return {"Bucket": self.bucket, "Key": key}

    def sign_upload(self, organization_id, upload_id, size):
        """Call only after checking membership and reserving bytes against quota."""
        if type(size) is not int or not 0 < size <= 100 * 1024 * 1024:
            raise ValueError("Dataset size must be between one byte and 100 MiB.")
        params = self._object(organization_id, upload_id)
        return self.client.generate_presigned_url(
            "put_object", Params={**params, "ContentLength": size}, ExpiresIn=300
        )

    def open_version(self, organization_id, upload_id):
        """Caller must authorize the version and close the returned streaming body."""
        return self.client.get_object(**self._object(organization_id, upload_id))["Body"]

    def verify_upload(self, organization_id, upload_id, reserved_size):
        """Verify the stored size and return the ETag for subsequent conditional reads."""
        obj = self.client.head_object(**self._object(organization_id, upload_id))
        if obj["ContentLength"] != reserved_size:
            raise ValueError("Uploaded dataset size differs from the reserved size.")
        return obj["ETag"]
