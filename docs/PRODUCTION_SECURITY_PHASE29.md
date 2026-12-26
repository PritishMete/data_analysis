# InsightFlow Production Security Phase 29

Previous commit: `8b7fe57c0eab60ed8cc666d71357e7734e30af8a`  
Branch: `codex/database-privilege-reconciliation`

## Summary

Phase 29 adds fail-closed, read-only provider preflight tooling and a machine-readable evidence scaffold for all 183 inventory entries. The tooling only checks configuration and DNS; it does not invoke provider mutations, read production data, or claim hosted verification. Full platform readiness remains **NO-GO**.

## Implemented files

- `scripts/security/hosted/preflight.py` — Supabase, AWS and Oracle preflight checks with human/JSON output, redacted errors, timeouts delegated to DNS resolution, and non-zero exit when blocked.
- `scripts/security/hosted/evidence_scaffold.py` — parses the authoritative inventory into 183 evidence records without changing classifications.
- `docs/security/endpoint_evidence.json` — generated 183-record evidence scaffold.
- `tests/test_hosted_preflight.py` — fail-closed, no-mutation and inventory-count tests.

## Readiness matrix

| Provider | Minimum access | Dependent checks | Current status | User action |
|---|---|---|---|---|
| Supabase | `INSIGHTFLOW_SUPABASE_URL`; for runtime, isolated project, non-production identities and catalog access | RLS/policies, JWT identity, organization/branch isolation, revocation, denied-write side effects | BLOCKED without configured URL/runtime identities | Provide isolated staging project and synthetic identities; never use production records |
| AWS | `AWS_REGION` plus `AWS_PROFILE` or temporary credentials; runtime additionally needs disposable identity/workspace and CloudWatch read access | Lambda identity, IAM, deployed auth transaction, denied role/scope cases, rollback | BLOCKED without explicit identity; no transaction harness invoked | Provide least-privilege read/test access and safe non-production transaction target |
| Oracle | `INSIGHTFLOW_ORACLE_HOST` and `INSIGHTFLOW_ORACLE_USER`; approved SSH/VPN path | VM identity, services, ports, TLS, logs, upload integration | BLOCKED without approved host/path | Restore Oracle Console or provide existing SSH/VPN recovery path; do not send private keys |

The preflight intentionally does not request administrator access and never reads private-key contents.

## Test results

Command:

```text
python -m pytest tests/test_hosted_preflight.py -q --tb=short
```

Result: `3 passed, 0 failed, 0 skipped, 0 errors`.

The tests validate missing-configuration fail-closed behavior, redacted/no-mutation behavior, and exactly 183 generated evidence records. They are tooling tests, not hosted security evidence.

## Endpoint evidence

`docs/security/endpoint_evidence.json` contains 183 records with method, route, classification, evidence list, infrastructure dependency, missing requirement and last-verification fields. Existing classifications are preserved: 5 Verified, 92 Partially Verified, 86 Unverified. No endpoint was upgraded.

## Release decision

Public website and local/disposable RBAC evidence may remain available, but hosted Supabase runtime, AWS authenticated transaction and Oracle host verification remain unresolved. Full platform production readiness is **NO-GO** until those gates have actual independent evidence.
