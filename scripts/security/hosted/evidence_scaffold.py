"""Generate a redacted endpoint evidence scaffold from the authoritative inventory."""
from __future__ import annotations

import argparse
import json
import re
from datetime import datetime, timezone
from pathlib import Path

ROW = re.compile(r"^\| (GET|POST|PUT|PATCH|DELETE) \| `([^`]+)` \|.*\| (Verified|Partially verified|Unverified)[^|]*\|")


def build(path: Path) -> list[dict[str, object]]:
    output = []
    for line in path.read_text(encoding="utf-8").splitlines():
        match = ROW.match(line)
        if match:
            method, route, classification = match.groups()
            output.append({"id": f"{method} {route}", "method": method, "route": route, "classification": classification, "evidence": [], "infrastructure_dependency": None, "missing_requirement": "endpoint-specific runtime evidence", "last_verified_utc": None})
    return output


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("inventory", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    records = build(args.inventory)
    args.output.write_text(json.dumps({"generated_utc": datetime.now(timezone.utc).isoformat(), "total": len(records), "records": records}, indent=2) + "\n", encoding="utf-8")
    print(f"wrote {len(records)} endpoint records to {args.output}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
