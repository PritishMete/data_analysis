"""Run the v10 authorization acceptance against one disposable local PostgreSQL cluster."""

from __future__ import annotations

import json
import os
import shutil
import socket
import subprocess
import sys
import tempfile
from datetime import datetime, timezone
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
PORT = 55432
SECONDARY_PORT = 55433
DB_NAME = "insightflow_authz_test"
RUNNER_VERSION = "v10"
TIMEOUT_SECONDS = 300


def run(command: list[str], *, env: dict[str, str] | None = None) -> subprocess.CompletedProcess[str]:
    return subprocess.run(command, cwd=ROOT, env=env, text=True, capture_output=True)


def port_open(port: int) -> bool:
    with socket.socket() as sock:
        sock.settimeout(0.5)
        return sock.connect_ex(("127.0.0.1", port)) == 0


def main() -> int:
    env_file = Path(tempfile.gettempdir()) / f"insightflow-authz-v8-{os.getpid()}.env"
    data_dir = Path(tempfile.gettempdir()) / f"insightflow-authz-postgres-16-v8-{os.getpid()}"
    setup = subprocess.run([
        "powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
        str(ROOT / "tools" / "setup_authz_test_postgres.ps1"),
        "-Port", str(PORT), "-DataDirectory", str(data_dir), "-EnvironmentFile", str(env_file),
    ], cwd=ROOT, text=True)
    if setup.returncode:
        print(setup.stdout, end="")
        print(setup.stderr, end="", file=sys.stderr)
        return setup.returncode
    child_env = os.environ.copy()
    for line in env_file.read_text(encoding="utf-8").splitlines():
        key, value = line.split("=", 1)
        child_env[key] = value
    child_env["AUTHZ_TEST_DATABASE_URL"] = child_env["DATABASE_URL"]
    child_env["PYTHONPATH"] = str(ROOT) + os.pathsep + child_env.get("PYTHONPATH", "")
    try:
        pytest = subprocess.run([sys.executable, "-m", "pytest", "-q", "tests/integration/test_oracle_authorization_acceptance.py"], cwd=ROOT, env=child_env, text=True, capture_output=True, timeout=TIMEOUT_SECONDS)
    except subprocess.TimeoutExpired as exc:
        pytest = subprocess.CompletedProcess(exc.cmd, 124, exc.stdout or "", exc.stderr or "")
        print(f"BLOCKER: acceptance suite exceeded {TIMEOUT_SECONDS} seconds and was terminated.", file=sys.stderr)
    print(pytest.stdout, end="")
    print(pytest.stderr, end="", file=sys.stderr)
    evidence = ROOT / "docs" / "oracle-authorization-acceptance-evidence.json"
    payload = json.loads(evidence.read_text(encoding="utf-8")) if evidence.exists() else {"status": "BLOCKED", "observations": {}}
    payload["runner"] = {"version": RUNNER_VERSION, "started_at_utc": datetime.now(timezone.utc).isoformat(), "database_port": PORT, "secondary_port": SECONDARY_PORT, "timeout_seconds": TIMEOUT_SECONDS, "ambient_database_url_used": False}
    if pytest.returncode == 124:
        payload.setdefault("blockers", []).append({"status": "BLOCKED", "detail": f"Acceptance suite exceeded the bounded {TIMEOUT_SECONDS}-second runner timeout after recording partial real-stack observations."})
        payload["status"] = "BLOCKED"
    evidence.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    teardown = subprocess.run([
        "powershell", "-NoProfile", "-ExecutionPolicy", "Bypass", "-File",
        str(ROOT / "tools" / "teardown_authz_test_postgres.ps1"), "-DataDirectory", str(data_dir), "-Port", str(PORT),
    ], cwd=ROOT, text=True)
    if teardown.stdout:
        print(teardown.stdout, end="")
    if teardown.stderr:
        print(teardown.stderr, end="", file=sys.stderr)
    closed = not port_open(PORT) and not port_open(SECONDARY_PORT)
    payload = json.loads(evidence.read_text(encoding="utf-8"))
    payload["teardown"] = {"cluster_removed": not data_dir.exists(), "port_55432_closed": not port_open(PORT), "port_55433_closed": not port_open(SECONDARY_PORT), "ports_closed": closed}
    payload["status"] = "PASS" if pytest.returncode == 0 and teardown.returncode == 0 and closed else "BLOCKED"
    evidence.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    report = ROOT / "docs" / "oracle-authorization-acceptance-test-report.md"
    observations = payload.get("observations", {})
    passed = sum(1 for item in observations.values() if item.get("passed"))
    failed = [name for name, item in observations.items() if not item.get("passed")]
    report.write_text("""# InsightFlow v10 PostgreSQL authorization acceptance\n\n""" + f"- Branch: `codex/acceptance-cleanup-recovery-v10`\n- Database: loopback PostgreSQL 16 on `127.0.0.1:{PORT}`, `{DB_NAME}`\n- Observations: {passed}/36 required observations passed; {len(observations)}/36 were recorded\n- Result: **{payload['status']}**\n- Teardown: ports 55432/55433 closed: `{payload.get('teardown', {}).get('ports_closed')}`; disposable cluster removed: `{payload.get('teardown', {}).get('cluster_removed')}`\n- Failed observations: {', '.join(failed) if failed else 'none'}\n\nEvidence is generated from the test run in `oracle-authorization-acceptance-evidence.json`; credentials are not recorded.\n", encoding="utf-8")
    env_file.unlink(missing_ok=True)
    return 0 if payload["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
