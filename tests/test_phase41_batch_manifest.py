import json
from pathlib import Path


def test_phase41_selection_is_unique_and_excludes_phase38_routes():
    data = json.loads(Path("docs/security/phase41_batch.json").read_text(encoding="utf-8"))
    selected = [item["route"] for item in data["selected"]]
    assert len(selected) == 5
    assert len(set(selected)) == 5
    assert "GET /v1/authz/management/overview" in data["phase40_overlap"]
    assert "GET /v1/authz/management/overview" not in selected
    assert data["runtime_status"] == "blocked_pending_route_specific_fixtures"
