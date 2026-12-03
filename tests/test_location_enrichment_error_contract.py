from fastapi.testclient import TestClient

from main import app
import main


def test_location_enrichment_sanitizes_unexpected_errors(monkeypatch):
    async def fail_enrichment(*args, **kwargs):
        raise RuntimeError("private upstream address and credential marker")

    monkeypatch.setattr(main, "enrich_rows", fail_enrichment)
    monkeypatch.setenv("INSIGHTFLOW_AUTH_REQUIRED", "false")
    monkeypatch.setenv("INSIGHTFLOW_ENV", "test")

    response = TestClient(app).post(
        "/location/enrich",
        json={"columns": ["city"], "rows": [{"city": "example"}]},
    )

    assert response.status_code == 500
    assert response.json() == {"detail": "Location enrichment failed."}
    assert "private upstream address" not in response.text
    assert "credential marker" not in response.text
