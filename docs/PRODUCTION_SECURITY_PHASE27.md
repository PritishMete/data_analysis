# InsightFlow Production Security Phase 27

Previous commit: `284ec6b87a07bd5d7b75406ee72a6aa2c4badfd3`  
Branch: `codex/database-privilege-reconciliation`

## Executive summary

The existing PostgreSQL authorization integration suite was rerun against a fresh local PostgreSQL 16 container. All 25 tests executed successfully. The run confirms the existing assignment-index, management-scope, diagnostic, invitation, delegation, revocation, mutation, rollback and ACL regression coverage remains green on the current code.

No authorization defect was reproduced, no speculative code change was made, and no endpoint classification was upgraded. The suite is integration evidence, not proof that all 183 HTTP endpoints are fully verified. Hosted Supabase runtime, deployed AWS transaction, and Oracle host gates remain open; full platform readiness is **NO-GO**.

## Baseline and inspected coverage

The Phase 26 baseline remains 5 Verified, 92 Partially Verified, and 86 Unverified (183 total). The inventory was reviewed against the existing tests. Relevant endpoint-specific evidence already present includes management assignment/overview/people/location/audit routes, diagnostic session/event routes, dataset and copy-control workflows, Excel handoff, invitation/delegation and revocation paths. Many inventory rows still explicitly identify missing foreign-tenant, reassignment, grant-withdrawal, storage, or endpoint-specific side-effect evidence.

The complete PostgreSQL module is `tests/test_authz_assignment_index_postgres.py`; `tests/test_authz` is not a repository path. No new parallel authorization harness was introduced.

## Runtime execution

Safety controls:

- Started a fresh `postgres:16` container with database `insightflow_authz_test` on local port `55433`.
- Set only `AUTHZ_TEST_DATABASE_URL` to that local database.
- The fixture asserted the required database name and local host before resetting schemas and applying the real migration chain.
- Removed the container after the run.
- No production URL, Supabase project, AWS resource, Oracle VM, credentials, or production data were used.

Command:

```text
python -m pytest tests/test_authz_assignment_index_postgres.py -q --tb=short
```

Result:

```text
25 passed in 92.55s (0:01:32)
```

Passed: 25  
Failed: 0  
Skipped: 0  
Errors: 0  
Deselects: 0

The passing run is disposable PostgreSQL evidence. It is not hosted Supabase or deployed AWS evidence.

## Defects and inventory disposition

No reproducible authorization vulnerability was discovered during this phase, so no security code fix or regression test was added. Promoting additional rows would be unsupported because the remaining gaps require endpoint-specific HTTP assertions for the exact route, role, organization/branch/resource scope, and mutation side effects. The inventory remains exactly:

- Verified: 5
- Partially Verified: 92
- Unverified: 86
- Total: 183

## External gates

### Supabase hosted runtime — PARTIALLY VERIFIED

Prior read-only catalog evidence remains available, but no hosted authenticated transaction with disposable identities was executed. Required closure is an isolated staging project or explicitly approved non-production project, synthetic role identities, and captured positive/negative RLS and mutation results with before/after state assertions.

### AWS authenticated transaction — PARTIALLY VERIFIED

Function identity, region, image tag/digest and execution-role inspection are recorded. No authenticated deployed transaction was run because no approved disposable identity/workspace and safe mutation target were supplied. Required closure is one authorized transaction plus denied role, foreign organization/branch and revoked-membership cases with sanitized responses and state assertions.

### Oracle host verification — BLOCKED

The prior Oracle Console attempt failed DNS/access resolution. No approved SSH, VPN, or alternate recovery path is available. Host identity, services, ports, logs, firewall and upload integration remain unverified. Restore console or approved key/VPN access before running read-only host checks.

## Release assessment

| Gate | Status | Evidence | Remaining action |
|---|---|---|---|
| Public website | VERIFIED | Prior availability evidence | Continue monitoring |
| Local application/RBAC | VERIFIED | Disposable PostgreSQL/Auth, HTTP, mutation and adversarial evidence; current 25-test rerun green | Rerun on relevant code changes |
| PostgreSQL integration tests | VERIFIED | 25 passed, 0 failed, 0 skipped | Preserve CI isolation |
| Supabase hosted runtime | PARTIALLY VERIFIED | Read-only hosted catalog inspection | Execute approved hosted runtime tests |
| AWS authenticated transaction | PARTIALLY VERIFIED | Deployment identity and image/IAM inspection | Execute safe authenticated/denied transactions |
| Oracle host verification | BLOCKED | Console access failure | Restore console or approved SSH/VPN recovery |
| Full platform readiness | NOT VERIFIED | Mandatory external gates remain open | Close external gates and obtain release approval |

Production recommendation: **NO-GO for full platform readiness**. The public website may remain available; unverified management and sensitive workflows must retain their existing restrictions.
