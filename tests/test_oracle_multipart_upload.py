from unittest.mock import Mock

import pytest
from botocore.exceptions import ClientError

from dataset_storage.oracle_objects import OracleDatasetObjects


UPLOAD = "01234567-89ab-cdef-8123-456789abcdef"


def missing():
    return ClientError({"Error": {"Code": "NotFound"},
                        "ResponseMetadata": {"HTTPStatusCode": 404}}, "HeadObject")


def test_signs_only_reserved_part_lengths():
    client = Mock()
    client.create_multipart_upload.return_value = {"UploadId": "session"}
    objects = OracleDatasetObjects(client, "bucket")
    session, urls = objects.begin_upload("org", UPLOAD, objects.PART_BYTES + 5)
    assert session == "session" and len(urls) == 2
    calls = client.generate_presigned_url.call_args_list
    assert [(c.kwargs["Params"]["PartNumber"], c.kwargs["Params"]["ContentLength"])
            for c in calls] == [(1, objects.PART_BYTES), (2, 5)]


def test_incomplete_upload_cannot_be_finalized():
    client = Mock()
    client.head_object.side_effect = missing()
    client.list_parts.return_value = {"Parts": [{"PartNumber": 1, "Size": 3, "ETag": "abc"}]}
    with pytest.raises(ValueError, match="acknowledged"):
        OracleDatasetObjects(client, "bucket").finish_upload("org", UPLOAD, "session", 4)
    client.complete_multipart_upload.assert_not_called()


def test_completion_checks_persisted_object_and_supports_retry():
    client = Mock()
    stored = {"ContentLength": 4, "ETag": "stored"}
    client.head_object.side_effect = [missing(), stored, stored]
    client.list_parts.return_value = {"Parts": [{"PartNumber": 1, "Size": 4, "ETag": "abc"}]}
    objects = OracleDatasetObjects(client, "bucket")
    for _ in range(2):
        assert objects.finish_upload("org", UPLOAD, "session", 4) == "stored"
    client.complete_multipart_upload.assert_called_once()



def test_abort_upload_cancels_stale_multipart_session():
    client = Mock()
    objects = OracleDatasetObjects(client, "bucket")
    objects.abort_upload("org", UPLOAD, "session")
    client.abort_multipart_upload.assert_called_once_with(
        Bucket="bucket",
        Key=f"organizations/org/uploads/{UPLOAD}/original.csv",
        UploadId="session",
    )


def test_cleanup_preserves_completed_object():
    client = Mock()
    assert OracleDatasetObjects(client, "bucket").cleanup_upload("org", UPLOAD, "session") is False
    client.abort_multipart_upload.assert_not_called()


def test_cleanup_releases_only_after_confirmed_absence():
    client = Mock()
    client.head_object.side_effect = missing()
    assert OracleDatasetObjects(client, "bucket").cleanup_upload("org", UPLOAD, "session") is True
    client.abort_multipart_upload.assert_called_once()


def test_cleanup_failure_does_not_confirm_release():
    client = Mock()
    client.head_object.side_effect = missing()
    client.abort_multipart_upload.side_effect = RuntimeError("unavailable")
    with pytest.raises(RuntimeError):
        OracleDatasetObjects(client, "bucket").cleanup_upload("org", UPLOAD, "session")


def test_cleanup_keeps_unknown_multipart_reservation():
    client = Mock()
    client.head_object.side_effect = missing()
    assert OracleDatasetObjects(client, "bucket").cleanup_upload("org", UPLOAD, None) is False
    client.abort_multipart_upload.assert_not_called()
