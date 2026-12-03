"""Keep production publication and credentials out of legacy Excel validation."""

import re
from pathlib import Path


WORKFLOWS = Path(__file__).resolve().parents[1] / ".github" / "workflows"


def test_gh_pages_has_one_canonical_publisher_in_current_revision():
    publishers = set()
    for path in WORKFLOWS.glob("*.yml"):
        source = path.read_text(encoding="utf-8")
        commands = re.sub(r"\\\r?\n\s*", " ", source)
        if re.search(r"\bgit\b[^\n]*\bpush\b[^\n]*\bgh-pages\b", commands):
            publishers.add(path.name)
    assert publishers == {"flutter-web-pages.yml"}


def test_legacy_excel_validation_has_no_production_credentials_or_write_token():
    source = (WORKFLOWS / "excel-addin-deploy.yml").read_text(encoding="utf-8")
    assert re.search(r"(?m)^permissions:\s*\n\s+contents:\s*read\s*$", source)
    assert not re.search(r"(?m)^\s*contents:\s*write\b", source)
    assert not re.search(r"(?m)^\s*environment:\s*", source)
    assert "secrets." not in source
