import json
from pathlib import Path


def test_phase36_batch_has_25_real_inventory_routes_and_explicit_gaps():
    manifest = json.loads(Path("docs/security/phase36_batch1.json").read_text(encoding="utf-8"))
    inventory = Path("docs/HTTP_AUTHORIZATION_INVENTORY.md").read_text(encoding="utf-8")
    assert len(manifest["endpoints"]) == 25
    ids = {(item["method"], item["route"]) for item in manifest["endpoints"]}
    assert len(ids) == 25
    for item in manifest["endpoints"]:
        assert f"| {item['method']} | `{item['route']}` |" in inventory
        assert item["test"]
        assert item["gap"]
        assert item["status"] == "Partially Verified"
