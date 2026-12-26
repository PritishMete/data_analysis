import json

from scripts.security.hosted.evidence_scaffold import build
from scripts.security.hosted.preflight import aws, oracle, supabase
from scripts.security.hosted.run_preflight import main


def test_preflights_fail_closed_without_configuration(monkeypatch):
    for key in ("INSIGHTFLOW_SUPABASE_URL", "AWS_REGION", "AWS_PROFILE", "AWS_ACCESS_KEY_ID", "AWS_SESSION_TOKEN", "INSIGHTFLOW_ORACLE_HOST", "INSIGHTFLOW_ORACLE_USER"):
        monkeypatch.delenv(key, raising=False)
    assert supabase().status == "BLOCKED"
    assert aws().status == "BLOCKED"
    assert oracle().status == "BLOCKED"


def test_evidence_scaffold_accounts_for_all_inventory_rows(tmp_path):
    records = build(__import__("pathlib").Path("docs/HTTP_AUTHORIZATION_INVENTORY.md"))
    assert len(records) == 183
    output = tmp_path / "evidence.json"
    output.write_text(json.dumps(records), encoding="utf-8")
    assert json.loads(output.read_text(encoding="utf-8"))[0]["missing_requirement"]


def test_preflight_does_not_attempt_provider_mutation(monkeypatch):
    monkeypatch.setenv("INSIGHTFLOW_SUPABASE_URL", "https://example.invalid")
    result = supabase()
    assert result.status == "BLOCKED"
    assert "mutation" in result.detail or "resolve" in result.detail


def test_unified_runner_reports_blocked_and_nonzero(monkeypatch, capsys):
    for key in ("INSIGHTFLOW_SUPABASE_URL", "AWS_REGION", "AWS_PROFILE", "AWS_ACCESS_KEY_ID", "AWS_SESSION_TOKEN", "INSIGHTFLOW_ORACLE_HOST", "INSIGHTFLOW_ORACLE_USER"):
        monkeypatch.delenv(key, raising=False)
    assert main(["--json"]) == 2
    payload = json.loads(capsys.readouterr().out)
    assert payload["overall"] == "BLOCKED"
    assert all(item["status"] == "BLOCKED" for item in payload["results"])
