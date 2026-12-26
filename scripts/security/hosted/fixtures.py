"""Fail-closed hosted test-fixture planning and environment validation.

This module deliberately does not call Supabase or create identities. It
produces a deterministic plan and requires an explicit, allowlisted staging
target before a future provisioning adapter may be enabled.
"""
from __future__ import annotations

import argparse
import json
import os
import uuid
from dataclasses import asdict, dataclass


PRODUCTION_PROJECT = "zfdgwnipdyrpbardqoql"
ROLES = ("organization_owner", "branch_head", "manager", "team_lead", "employee", "external_viewer", "suspended", "revoked")


@dataclass(frozen=True)
class IdentityPlan:
    key: str
    role: str
    organization: str
    branch: str
    team: str
    status: str


def validate_target(project_ref: str | None = None, environment: str | None = None, allowlist: str | None = None) -> tuple[bool, str]:
    project_ref = (project_ref or os.getenv("HOSTED_TEST_PROJECT_REF", "")).strip()
    environment = (environment or os.getenv("HOSTED_TEST_ENV", "")).strip().lower()
    allowed = {item.strip() for item in (allowlist or os.getenv("HOSTED_TEST_PROJECT_ALLOWLIST", "")).split(",") if item.strip()}
    if not project_ref or not environment:
        return False, "HOSTED_TEST_PROJECT_REF and HOSTED_TEST_ENV are required"
    if project_ref == PRODUCTION_PROJECT:
        return False, "production Supabase project is never an authorized fixture target"
    if environment not in {"staging", "development", "test"}:
        return False, "environment must be staging, development, or test"
    if project_ref not in allowed:
        return False, "project is not in HOSTED_TEST_PROJECT_ALLOWLIST"
    return True, "allowlisted non-production target"


def plan(run_id: str | None = None) -> list[IdentityPlan]:
    suffix = (run_id or os.getenv("HOSTED_TEST_RUN_ID") or uuid.uuid4().hex[:12]).replace("-", "")[:24]
    return [IdentityPlan(f"{role}_{suffix}", role, "synthetic_org_a", "branch_a", "team_a", "planned") for role in ROLES]


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--plan", action="store_true", help="emit a synthetic identity plan; never provisions")
    args = parser.parse_args(argv)
    ok, detail = validate_target()
    payload = {"status": "READY_FOR_EXPLICIT_PROVISIONING" if ok else "BLOCKED", "detail": detail, "mutation_performed": False}
    if args.plan:
        payload["identities"] = [asdict(item) for item in plan()]
    print(json.dumps(payload, sort_keys=True))
    return 0 if ok else 2


if __name__ == "__main__":
    raise SystemExit(main())
