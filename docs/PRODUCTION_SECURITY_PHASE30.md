# InsightFlow Production Security Phase 30

Previous Phase 29 commits: `8795768429996b38b5364a5569a7087d8fafa859`, `b8e728f118376b891b0af8c46f03b5703ddd980d`  
Branch: `codex/database-privilege-reconciliation`

## Summary

Audited the Phase 29 preflight implementation, added a unified provider runner, added stable endpoint IDs to the evidence scaffold, and created a practical minimum-access checklist. The pipeline fails closed when provider access is absent. No hosted verification or production mutation is claimed.

## Implementation audit and changes

- `scripts/security/hosted/preflight.py`: retained fail-closed, read-only checks and redacted configuration errors.
- `scripts/security/hosted/run_preflight.py`: unified `--provider` and `--json` command with nonzero exit when any selected provider is blocked.
- `scripts/security/hosted/evidence_scaffold.py`: evidence records now include stable `METHOD route` IDs; total remains 183.
- `tests/test_hosted_preflight.py`: added unified-runner blocked-status regression test.
- `docs/security/HOSTED_ACCESS_REQUIREMENTS.md`: minimum access and test checklist.
- `docs/security/endpoint_evidence.json`: regenerated with 183 stable-ID records.

## Commands and results

```text
python -m pytest tests/test_hosted_preflight.py -q --tb=short
4 passed, 0 failed, 0 skipped, 0 errors

python -m scripts.security.hosted.run_preflight --json
overall=BLOCKED; Supabase=BLOCKED; AWS=BLOCKED; Oracle=BLOCKED
```

The preflight test suite uses mocks/environment control only to test tooling behavior. It is not hosted security evidence.

## Endpoint evidence audit

The generated evidence file has 183 unique IDs and preserves the baseline: 5 Verified, 92 Partially Verified, 86 Unverified. No record was upgraded. Missing evidence remains explicit per record.

## Hosted execution plans

- Supabase: supply an isolated project, catalog read access and non-production role identities; inspect RLS/JWT/policies, then run allowed/denied organization, branch, revocation and mutation tests with state snapshots.
- AWS: supply region/account read access, Lambda/CloudWatch inspection and a disposable identity/workspace; run authorized, denied, foreign-scope and revoked-membership requests with request IDs and state assertions.
- Oracle: restore Console or approved SSH/VPN access; run read-only host/service/port/TLS/log checks before considering any network remediation.

## Release decision

The public website and local evidence may remain available. Supabase hosted runtime, AWS authenticated transactions and Oracle host verification remain blocked. Full platform production readiness is **NO-GO**.
