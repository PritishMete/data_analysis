from fastapi import FastAPI
from fastapi.responses import StreamingResponse

from tests.integration.test_oracle_authorization_acceptance import (
    _run_real_asgi_request,
)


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
