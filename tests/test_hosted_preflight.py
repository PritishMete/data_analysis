import json

from scripts.security.hosted.evidence_scaffold import build
from scripts.security.hosted.preflight import aws, oracle, supabase
from scripts.security.hosted.run_preflight import main
from scripts.security.hosted.fixtures import PRODUCTION_PROJECT, plan, validate_target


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


def test_fixture_target_rejects_production_and_unknown_projects():
    assert validate_target(PRODUCTION_PROJECT, "staging", PRODUCTION_PROJECT)[0] is False
    assert validate_target("unknown", "staging", "other")[0] is False


def test_fixture_plan_contains_all_existing_roles():
    roles = {item.role for item in plan("phase32")}
    assert roles == {"organization_owner", "branch_head", "manager", "team_lead", "employee", "external_viewer", "suspended", "revoked"}


def test_fixture_accepts_only_allowlisted_nonproduction_target():
    ok, detail = validate_target("staging-ref", "staging", "staging-ref")
    assert ok is True
    assert "allowlisted" in detail


def test_fixture_run_id_is_deterministic_and_unique():
    first = [item.key for item in plan("run-a")]
    second = [item.key for item in plan("run-a")]
    third = [item.key for item in plan("run-b")]
    assert first == second
    assert first != third
