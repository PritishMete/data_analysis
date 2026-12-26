"""Unified read-only hosted verification preflight entry point."""
from __future__ import annotations

import argparse
import json
from dataclasses import asdict

from . import preflight


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--provider", choices=("supabase", "aws", "oracle", "all"), default="all")
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args(argv)
    funcs = {"supabase": preflight.supabase, "aws": preflight.aws, "oracle": preflight.oracle}
    results = [funcs[name]() for name in funcs if args.provider in {name, "all"}]
    payload = [asdict(item) for item in results]
    if args.json:
        print(json.dumps({"results": payload, "overall": "READY_FOR_READ_ONLY_CHECKS" if all(item["status"] == "READY_FOR_READ_ONLY_CHECKS" for item in payload) else "BLOCKED"}, sort_keys=True))
    else:
        for item in payload:
            print(f"{item['provider']}: {item['status']} — {item['detail']}")
    return 0 if all(item.status == "READY_FOR_READ_ONLY_CHECKS" for item in results) else 2


if __name__ == "__main__":
    raise SystemExit(main())
