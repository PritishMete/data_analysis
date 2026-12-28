"""Fail-closed, read-only provider readiness checks.

These checks establish whether the minimum connection configuration exists;
they do not perform authorization transactions or mutate provider state.
"""
from __future__ import annotations

import argparse
import json
import os
import socket
import sys
from dataclasses import asdict, dataclass
from datetime import datetime, timezone
from urllib.parse import urlparse


@dataclass
class Result:
    provider: str
    status: str
    checks: list[str]
    missing: list[str]
    detail: str
    timestamp_utc: str


def _now() -> str:
    return datetime.now(timezone.utc).isoformat()


def _url_result(provider: str, env_name: str, require_host: bool = True) -> Result:
    raw = os.getenv(env_name, "").strip()
    if not raw:
        return Result(provider, "BLOCKED", [], [env_name], f"{env_name} is not configured", _now())
    parsed = urlparse(raw)
    if parsed.scheme not in {"http", "https"} or not parsed.hostname:
        return Result(provider, "BLOCKED", [], [env_name], f"{env_name} is malformed", _now())
    checks = [f"configured:{env_name}", f"scheme:{parsed.scheme}", f"host:{parsed.hostname}"]
    if require_host:
        try:
            socket.getaddrinfo(parsed.hostname, parsed.port or (443 if parsed.scheme == "https" else 80), type=socket.SOCK_STREAM)
            checks.append("dns:resolved")
        except OSError:
            return Result(provider, "BLOCKED", checks, ["network reachability"], "host does not resolve", _now())
    return Result(provider, "READY_FOR_READ_ONLY_CHECKS", checks, [], "configuration is present; no provider mutation performed", _now())


def supabase() -> Result:
    return _url_result("supabase", "INSIGHTFLOW_SUPABASE_URL")


def aws() -> Result:
    region = os.getenv("AWS_REGION", "").strip()
    profile = os.getenv("AWS_PROFILE", "").strip()
    if not region:
        return Result("aws", "BLOCKED", [], ["AWS_REGION"], "AWS_REGION is not configured", _now())
    if not profile and not (os.getenv("AWS_ACCESS_KEY_ID") and os.getenv("AWS_SESSION_TOKEN")):
        return Result("aws", "BLOCKED", [f"region:{region}"], ["AWS_PROFILE or temporary AWS credentials"], "no explicit AWS identity configured", _now())
    return Result("aws", "READY_FOR_READ_ONLY_CHECKS", [f"region:{region}", "identity-configured"], [], "credentials are present; no API call or mutation performed", _now())


def oracle() -> Result:
    host = os.getenv("INSIGHTFLOW_ORACLE_HOST", "").strip()
    user = os.getenv("INSIGHTFLOW_ORACLE_USER", "").strip()
    missing = [name for name, value in (("INSIGHTFLOW_ORACLE_HOST", host), ("INSIGHTFLOW_ORACLE_USER", user)) if not value]
    if missing:
        return Result("oracle", "BLOCKED", [], missing, "approved SSH/VPN host and username are required; private keys are never read", _now())
    try:
        socket.getaddrinfo(host, 22, type=socket.SOCK_STREAM)
    except OSError:
        return Result("oracle", "BLOCKED", [f"host:{host}"], ["host resolution/network access"], "host does not resolve", _now())
    return Result("oracle", "READY_FOR_READ_ONLY_CHECKS", [f"host:{host}", f"user:{user}"], [], "host resolves; no SSH connection or mutation performed", _now())


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--provider", choices=("supabase", "aws", "oracle", "all"), default="all")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)
    funcs = {"supabase": supabase, "aws": aws, "oracle": oracle}
    results = [funcs[name]() for name in funcs if args.provider in {name, "all"}]
    payload = [asdict(item) for item in results]
    if args.json:
        print(json.dumps(payload, sort_keys=True))
    else:
        for item in payload:
            print(f"{item['provider']}: {item['status']} — {item['detail']}")
    return 0 if all(item.status == "READY_FOR_READ_ONLY_CHECKS" for item in results) else 2


if __name__ == "__main__":
    sys.exit(main())
