import json
from pathlib import Path


def test_phase39_reconciles_remaining_routes_without_claiming_runtime_proof():
    data = json.loads(Path("docs/security/phase39_remaining_batch.json").read_text(encoding="utf-8"))
    assert data["remaining_route_count"] == len(data["routes"]) == 18
    assert len(set(data["routes"])) == 18
    assert all(route.startswith(("GET ", "POST ", "PATCH ")) for route in data["routes"])
