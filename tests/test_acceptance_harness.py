from fastapi import FastAPI
from fastapi.responses import StreamingResponse
import pytest

from tests.integration.test_oracle_authorization_acceptance import (
    _run_real_asgi_request,
)
from tests.oracle_authorization_acceptance_guard import validate_disposable_postgres


def test_acceptance_download_harness_reads_streamed_body():
    app = FastAPI()

    @app.get("/download")
    def download():
        return StreamingResponse(iter([b"hello"]))

    response = _run_real_asgi_request(
        app,
        method="GET",
        path="/download",
        headers={},
    )

    assert response.status_code == 200
    assert response.body == b"hello"


@pytest.mark.parametrize(
    "database_url",
    [
        "postgresql://role:password@127.0.0.1/insightflow_authz_test",
        "postgresql://role:password@127.0.0.1:5432/insightflow_authz_test",
    ],
)
def test_acceptance_database_guard_rejects_implicit_or_default_port(database_url):
    with pytest.raises(AssertionError):
        validate_disposable_postgres(database_url, database_url)
