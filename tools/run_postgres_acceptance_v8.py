"""Run the v11 authorization acceptance against one disposable local PostgreSQL cluster."""

from __future__ import annotations

import argparse
import json
import os
import re
import socket
import subprocess
import sys
import tempfile
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any


ROOT = Path(__file__).resolve().parents[1]
DEFAULT_PORT = 55442
DEFAULT_SECONDARY_PORT = 55443
DB_NAME = "insightflow_authz_test"
RUNNER_VERSION = "v11"
TIMEOUT_SECONDS = 300
EXPECTED_OBSERVATIONS = 36
EVIDENCE = ROOT / "docs" / "oracle-authorization-acceptance-evidence.json"
RUN_HISTORY = ROOT / "docs" / "oracle-authorization-acceptance-run-history.json"


def _utc_now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _decode(value: str | bytes | None) -> str:
    if value is None:
        return ""
    if isinstance(value, bytes):
        return value.decode("utf-8", errors="replace")
    return value


def _redact_log(value: str) -> str:
    """Keep run logs useful without persisting database credentials."""
    return re.sub(
        r"(?i)(postgres(?:ql)?(?:\+[^:/\s]+)?://)[^\s\r\n]+",
        r"\1<redacted>",
        value,
    )


def _command_text(command: list[str]) -> str:
    return subprocess.list2cmdline(command)


def _run(
    command: list[str],
    *,
    env: dict[str, str] | None = None,
    timeout: int | None = None,
    output_path: Path | None = None,
) -> subprocess.CompletedProcess[str]:
    if output_path is not None:
        with output_path.open("w", encoding="utf-8", newline="") as output:
            return subprocess.run(
                command,
                cwd=ROOT,
                env=env,
                text=True,
                stdout=output,
                stderr=subprocess.STDOUT,
                timeout=timeout,
            )
    return subprocess.run(
        command,
        cwd=ROOT,
        env=env,
        text=True,
        capture_output=True,
        timeout=timeout,
    )


def _port_open(port: int) -> bool:
    with socket.socket() as sock:
        sock.settimeout(0.5)
        return sock.connect_ex(("127.0.0.1", port)) == 0


def _verify_unused_port(port: int) -> None:
    if port < 1024 or port > 65535:
        raise ValueError("port must be between 1024 and 65535")
    if port == 5432:
        raise ValueError("the default PostgreSQL port 5432 is not permitted")
    if _port_open(port):
        raise RuntimeError(f"refusing to use already-listening loopback port {port}")
    with socket.socket() as sock:
        exclusive = getattr(socket, "SO_EXCLUSIVEADDRUSE", None)
        if exclusive is not None:
            sock.setsockopt(socket.SOL_SOCKET, exclusive, 1)
        try:
            sock.bind(("127.0.0.1", port))
        except OSError as exc:
            raise RuntimeError(f"loopback port {port} is not available") from exc


def _read_env_file(path: Path) -> dict[str, str]:
    values: dict[str, str] = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        if not line.strip():
            continue
        key, value = line.split("=", 1)
        values[key] = value
    required = {"DATABASE_URL", "AUTHZ_TEST_DATABASE_URL"}
    missing = sorted(required - values.keys())
    if missing:
        raise RuntimeError(f"setup did not provide required environment keys: {missing}")
    if values["DATABASE_URL"] != values["AUTHZ_TEST_DATABASE_URL"]:
        raise RuntimeError("setup produced mismatched database URL variables")
    return values


def _read_json(path: Path, default: dict[str, Any]) -> dict[str, Any]:
    if not path.exists():
        return default
    return json.loads(path.read_text(encoding="utf-8"))


def _write_json(path: Path, payload: dict[str, Any]) -> None:
    path.write_text(json.dumps(payload, indent=2, sort_keys=True) + "\n", encoding="utf-8")


def _git_sha() -> str:
    result = subprocess.run(
        ["git", "rev-parse", "HEAD"],
        cwd=ROOT,
        text=True,
        capture_output=True,
        check=True,
    )
    return result.stdout.strip()


def _matrix(payload: dict[str, Any]) -> tuple[dict[str, Any], list[str], list[str]]:
    observations = payload.get("observations", {})
    observed_names = set(observations)
    missing = sorted(
        name
        for name in _expected_observation_names()
        if name not in observed_names
    )
    failed = sorted(
        name
        for name, item in observations.items()
        if not item.get("passed")
    )
    matrix = {
        "expected_observations": EXPECTED_OBSERVATIONS,
        "observed_observations": len(observations),
        "missing": missing,
        "failed": failed,
        "skipped": [],
    }
    return matrix, missing, failed


def _expected_observation_names() -> set[str]:
    return {
        "managed_upload",
        "verified_membership",
        "owner_authorization_check",
        "owner_download",
        "employee_original_denial",
        "managed_original_rows",
        "managed_working_copy_create",
        "working_copy_rows",
        "cross_workspace_denial",
        "nonmember_denial",
        "missing_workspace_context",
        "suspended_membership",
        "revoked_membership",
        "grant_before_copy_denial",
        "dataset_copy_grant",
        "granted_working_copy",
        "dataset_copy_revoke",
        "revoked_copy_denial",
        "unverified_token",
        "invalid_token",
        "expired_token",
        "diagnostic_admin_owner_visibility",
        "diagnostic_admin_employee_denial",
        "diagnostic_session_visibility",
        "diagnostic_safe_event",
        "diagnostic_sensitive_payload_denial",
        "conversation_planning",
        "detail_analysis_allowed",
        "power_bi_allowed",
        "missing_bearer_managed_upload",
        "missing_bearer_managed_download",
        "missing_bearer_managed_rows",
        "missing_bearer_membership",
        "missing_bearer_conversation",
        "missing_bearer_detail_analysis",
        "missing_bearer_power_bi",
    }


def _append_blocker(payload: dict[str, Any], detail: str) -> None:
    payload.setdefault("blockers", []).append({"status": "BLOCKED", "detail": detail})


def _parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser()
    parser.add_argument("--port", type=int, default=DEFAULT_PORT)
    parser.add_argument("--secondary-port", type=int, default=DEFAULT_SECONDARY_PORT)
    return parser.parse_args()


def main() -> int:
    args = _parse_args()
    _verify_unused_port(args.port)
    _verify_unused_port(args.secondary_port)
    if args.port == args.secondary_port:
        raise ValueError("primary and secondary ports must be different")

    run_id = uuid.uuid4().hex
    started_at = _utc_now()
    data_dir = Path(tempfile.gettempdir()) / f"insightflow-authz-postgres-16-v11-{run_id}"
    env_file = Path(tempfile.gettempdir()) / f"insightflow-authz-v11-{run_id}.env"
    setup_log = Path(tempfile.gettempdir()) / f"insightflow-authz-v11-{run_id}.setup.log"
    teardown_log = Path(tempfile.gettempdir()) / f"insightflow-authz-v11-{run_id}.teardown.log"
    setup_command = [
        "powershell",
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        str(ROOT / "tools" / "setup_authz_test_postgres.ps1"),
        "-Port",
        str(args.port),
        "-DataDirectory",
        str(data_dir),
        "-EnvironmentFile",
        str(env_file),
    ]
    pytest_command = [
        sys.executable,
        "-m",
        "pytest",
        "-q",
        "tests/integration/test_oracle_authorization_acceptance.py",
    ]
    teardown_command = [
        "powershell",
        "-NoProfile",
        "-ExecutionPolicy",
        "Bypass",
        "-File",
        str(ROOT / "tools" / "teardown_authz_test_postgres.ps1"),
        "-DataDirectory",
        str(data_dir),
        "-Port",
        str(args.port),
    ]

    runner_metadata = {
        "version": RUNNER_VERSION,
        "started_at_utc": started_at,
        "database_host": "127.0.0.1",
        "database_port": args.port,
        "secondary_port": args.secondary_port,
        "database_name": DB_NAME,
        "python_executable": sys.executable,
        "timeout_seconds": TIMEOUT_SECONDS,
        "ambient_database_url_used": False,
        "port_verified_unused": True,
    }
    _write_json(
        EVIDENCE,
        {"status": "RUNNING", "observations": {}, "skips": [], "runner": runner_metadata},
    )

    setup_result: subprocess.CompletedProcess[str] | None = None
    pytest_exit_code: int | None = None
    pytest_stdout = ""
    pytest_stderr = ""
    runner_exception = ""
    teardown_result: subprocess.CompletedProcess[str] | None = None
    try:
        setup_result = _run(setup_command, timeout=60, output_path=setup_log)
        if setup_result.returncode == 0:
            values = _read_env_file(env_file)
            child_env = os.environ.copy()
            for key in (
                "DATABASE_URL",
                "AUTHZ_TEST_DATABASE_URL",
                "PGHOST",
                "PGPORT",
                "PGSERVICE",
                "PGSERVICEFILE",
                "PGUSER",
                "PGPASSWORD",
            ):
                child_env.pop(key, None)
            child_env.update(values)
            child_env["PYTHONPATH"] = str(ROOT) + os.pathsep + child_env.get("PYTHONPATH", "")
            try:
                pytest_result = _run(
                    pytest_command,
                    env=child_env,
                    timeout=TIMEOUT_SECONDS,
                )
                pytest_exit_code = pytest_result.returncode
                pytest_stdout = _decode(pytest_result.stdout)
                pytest_stderr = _decode(pytest_result.stderr)
            except subprocess.TimeoutExpired as exc:
                pytest_exit_code = 124
                pytest_stdout = _decode(exc.stdout)
                pytest_stderr = _decode(exc.stderr)
                pytest_stderr += (
                    f"\nBLOCKER: acceptance suite exceeded {TIMEOUT_SECONDS} seconds "
                    "and was terminated.\n"
                )
        else:
            runner_exception = f"setup exited with code {setup_result.returncode}"
    except Exception as exc:  # pragma: no cover - environment-specific runner failure
        runner_exception = f"{type(exc).__name__}: {exc}"
    finally:
        try:
            teardown_result = _run(teardown_command, timeout=60, output_path=teardown_log)
        except Exception as exc:  # pragma: no cover - environment-specific runner failure
            runner_exception = runner_exception or f"teardown {type(exc).__name__}: {exc}"
        env_file.unlink(missing_ok=True)

    payload = _read_json(EVIDENCE, {"status": "BLOCKED", "observations": {}})
    if pytest_exit_code == 124:
        _append_blocker(
            payload,
            f"Acceptance suite exceeded the bounded {TIMEOUT_SECONDS}-second runner timeout; "
            "the run is incomplete and no full-suite result is claimed.",
        )
    elif pytest_exit_code not in (None, 0):
        _append_blocker(
            payload,
            f"Acceptance pytest exited with code {pytest_exit_code}; see run history logs.",
        )
    if runner_exception:
        _append_blocker(payload, runner_exception)

    matrix, missing, failed = _matrix(payload)
    payload["matrix"] = matrix
    teardown = {
        "cluster_removed": not data_dir.exists(),
        "port_closed": not _port_open(args.port),
        "secondary_port_closed": not _port_open(args.secondary_port),
        "ports_closed": not _port_open(args.port) and not _port_open(args.secondary_port),
    }
    payload["runner"] = runner_metadata
    payload["teardown"] = teardown
    payload["status"] = (
        "PASS"
        if (
            pytest_exit_code == 0
            and not missing
            and not failed
            and teardown_result is not None
            and teardown_result.returncode == 0
            and teardown["cluster_removed"]
            and teardown["ports_closed"]
        )
        else "BLOCKED"
    )
    _write_json(EVIDENCE, payload)

    history = _read_json(RUN_HISTORY, {"schema_version": 1, "runs": []})
    history["runs"].append(
        {
            "run_id": run_id,
            "git_sha": _git_sha(),
            "started_at_utc": started_at,
            "finished_at_utc": _utc_now(),
            "commands": {
                "setup": _command_text(setup_command),
                "pytest": _command_text(pytest_command),
                "teardown": _command_text(teardown_command),
            },
            "target": {
                "host": "127.0.0.1",
                "port": args.port,
                "secondary_port": args.secondary_port,
                "database": DB_NAME,
                "postgres_major": 16,
                "ambient_database_url_used": False,
            },
            "exit_codes": {
                "setup": setup_result.returncode if setup_result else None,
                "pytest": pytest_exit_code,
                "teardown": teardown_result.returncode if teardown_result else None,
            },
            "cleanup": teardown,
            "status": payload["status"],
            "observations": payload.get("observations", {}),
            "matrix": matrix,
            "logs": {
                "setup_stdout": _redact_log(
                    setup_log.read_text(encoding="utf-8", errors="replace")
                    if setup_log.exists()
                    else ""
                ),
                "setup_stderr": "",
                "pytest_stdout": _redact_log(pytest_stdout),
                "pytest_stderr": _redact_log(pytest_stderr),
                "teardown_stdout": _redact_log(
                    teardown_log.read_text(encoding="utf-8", errors="replace")
                    if teardown_log.exists()
                    else ""
                ),
                "teardown_stderr": "",
            },
        }
    )
    _write_json(RUN_HISTORY, history)
    setup_log.unlink(missing_ok=True)
    teardown_log.unlink(missing_ok=True)

    observations = payload.get("observations", {})
    passed = sum(1 for item in observations.values() if item.get("passed"))
    report = ROOT / "docs" / "oracle-authorization-acceptance-test-report.md"
    report.write_text(
        "# InsightFlow v11 PostgreSQL authorization acceptance\n\n"
        + f"- Branch: `codex/acceptance-matrix-completion-v11`\n"
        + f"- Source commit: `{_git_sha()}`\n"
        + f"- Database: loopback PostgreSQL 16 on `127.0.0.1:{args.port}`, `{DB_NAME}`\n"
        + f"- Observations: {passed}/{EXPECTED_OBSERVATIONS} required observations passed; "
        + f"{len(observations)}/{EXPECTED_OBSERVATIONS} were recorded\n"
        + f"- Result: **{payload['status']}**\n"
        + f"- Teardown: primary/secondary ports closed: `{teardown['ports_closed']}`; "
        + f"disposable cluster removed: `{teardown['cluster_removed']}`\n"
        + f"- Missing observations: {', '.join(missing) if missing else 'none'}\n"
        + f"- Failed observations: {', '.join(failed) if failed else 'none'}\n"
        + f"- Run history: `docs/oracle-authorization-acceptance-run-history.json`\n\n"
        + "Evidence is generated from the real-stack test run; credentials and raw tokens are not recorded.\n",
        encoding="utf-8",
    )
    print(_redact_log(pytest_stdout), end="")
    print(_redact_log(pytest_stderr), end="", file=sys.stderr)
    print(json.dumps({"status": payload["status"], "matrix": matrix, "teardown": teardown}))
    return 0 if payload["status"] == "PASS" else 1


if __name__ == "__main__":
    raise SystemExit(main())
