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

    PART_BYTES = 16 * 1024 * 1024

    def begin_upload(self, organization_id, upload_id, size):
        key = self._object(organization_id, upload_id)
        multipart = self.client.create_multipart_upload(**key)["UploadId"]
        urls = []
        try:
            for offset in range(0, size, self.PART_BYTES):
                length = min(size - offset, self.PART_BYTES)
                urls.append(self.client.generate_presigned_url(
                    "upload_part", Params={**key, "UploadId": multipart,
                        "PartNumber": len(urls) + 1, "ContentLength": length},
                    ExpiresIn=3600,
                ))
        except Exception:
            self.client.abort_multipart_upload(**key, UploadId=multipart)
            raise
        return multipart, urls

    def finish_upload(self, organization_id, upload_id, multipart, size):
        from botocore.exceptions import ClientError

        key = self._object(organization_id, upload_id)
        try:
            return self.verify_upload(organization_id, upload_id, size)
        except ClientError as exc:
            if exc.response["ResponseMetadata"]["HTTPStatusCode"] != 404:
                raise
        parts = self.client.list_parts(**key, UploadId=multipart)["Parts"]
        expected = range(0, size, self.PART_BYTES)
        if len(parts) != len(expected) or any(
            part["PartNumber"] != index or part["Size"] != min(self.PART_BYTES, size - offset)
            for index, (part, offset) in enumerate(zip(parts, expected), start=1)
        ):
            raise ValueError("Oracle has not acknowledged all expected upload parts.")
        self.client.complete_multipart_upload(**key, UploadId=multipart, MultipartUpload={
            "Parts": [{"PartNumber": part["PartNumber"], "ETag": part["ETag"]} for part in parts]
        })
        return self.verify_upload(organization_id, upload_id, size)

    def open_version(self, organization_id, upload_id):
        """Caller must authorize the version and close the returned streaming body."""
        return self.client.get_object(**self._object(organization_id, upload_id))["Body"]

    def abort_upload(self, organization_id, upload_id, multipart):
        """Abort an abandoned multipart upload in OCI Object Storage."""
        self.client.abort_multipart_upload(
            **self._object(organization_id, upload_id),
            UploadId=multipart,
        )

    def cleanup_upload(self, organization_id, upload_id, multipart):
        """Keep completed objects; abort only incomplete uploads with known IDs."""
        from botocore.exceptions import ClientError

        key = self._object(organization_id, upload_id)
        try:
            self.client.head_object(**key)
            return False
        except ClientError as exc:
            if exc.response.get("ResponseMetadata", {}).get("HTTPStatusCode") != 404:
                raise
        # A missing multipart ID can mean a crash between OCI creation and DB save.
        # Keep its allowance reserved until an operator reconciles that session.
        if not multipart:
            return False
        try:
            self.abort_upload(organization_id, upload_id, multipart)
        except ClientError as exc:
            if exc.response.get("Error", {}).get("Code") != "NoSuchUpload":
                raise
        try:
            self.client.head_object(**key)
            return False
        except ClientError as exc:
            if exc.response.get("ResponseMetadata", {}).get("HTTPStatusCode") != 404:
                raise
        return True

    def verify_upload(self, organization_id, upload_id, reserved_size):
        """Verify the stored size and return the ETag for subsequent conditional reads."""
        obj = self.client.head_object(**self._object(organization_id, upload_id))
        if obj["ContentLength"] != reserved_size:
            raise ValueError("Uploaded dataset size differs from the reserved size.")
        return obj["ETag"]
