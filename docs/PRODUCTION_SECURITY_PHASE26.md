# InsightFlow Production Security Phase 26

Date: 2026-12-21  
Previous commit: `8a7a84200698f41d16e49e7a05556cbea152079c`  
Branch: `codex/database-privilege-reconciliation`

## Executive summary

The repository's real PostgreSQL authorization integration suite was executed against a newly created, local-only PostgreSQL 16 container. All 25 collected tests ran and passed. The container was removed after the run. No production database, Supabase project, AWS resource, Oracle VM, or production data was modified.

This closes the Phase 25 local test-execution gap. It does not close hosted Supabase runtime verification, AWS authenticated transaction verification, or Oracle host verification. Full platform readiness remains **NO-GO**.

## Baseline and test discovery

- Previous commit: `8a7a84200698f41d16e49e7a05556cbea152079c`
- Actual PostgreSQL module: `tests/test_authz_assignment_index_postgres.py`
- The requested path `tests/test_authz` does not exist.
- The module reads only `AUTHZ_TEST_DATABASE_URL` and asserts the database is named `insightflow_authz_test` on a local host (`localhost`, `127.0.0.1`, `::1`, or `postgres`).
- The earlier Phase 25 run skipped all 25 tests because `AUTHZ_TEST_DATABASE_URL` was unset.

## Disposable PostgreSQL execution

Safety setup:

1. Started a fresh `postgres:16` container named `insightflow-phase26-postgres`.
2. Created only the database `insightflow_authz_test` with a test-only password.
3. Bound it to local port `55432`.
4. Set `AUTHZ_TEST_DATABASE_URL` to `postgresql+psycopg://postgres:<test-only-password>@127.0.0.1:55432/insightflow_authz_test`.
5. The fixture independently revalidated the database name and local host before dropping/recreating test schemas and applying the repository migration chain.
6. Removed the container after completion.

Command:

```text
python -m pytest tests/test_authz_assignment_index_postgres.py -q --tb=short
```

Result:

```text
25 passed in 91.93s (0:01:31)
```

There were no failures, skips, or deselected tests in this execution. The suite exercised migration idempotency, role/membership scope, organization and branch isolation, invitation and delegation boundaries, revocation/inactive membership, mutation authorization, rollback/replay behavior, ACL reconciliation and future-default privilege checks. This is disposable PostgreSQL evidence, not hosted Supabase evidence.

## Hosted Supabase runtime

**Status: PARTIALLY VERIFIED**

Prior read-only SQL Editor/catalog evidence remains valid: hosted objects and grants were inspected, but no authenticated runtime transaction was executed with disposable hosted identities. The local 25-test result cannot substitute for hosted evidence.

Required closure evidence:

- A separately isolated staging project (or explicit approval for a non-production test project).
- Non-production Auth identities representing the required roles and scopes.
- Read-only owner/catalog access plus permission to create and remove synthetic test records.
- Captured allowed and denied responses for organization/branch isolation, revoked membership, suspended membership, and unauthorized mutations.
- Before/after state assertions proving denied writes have no side effects.

No hosted policy, data, or production privilege was changed in Phase 26.

## AWS Lambda authenticated transaction

**Status: PARTIALLY VERIFIED**

The previously recorded function identity, region, image tag/digest and execution-role inspection remain configuration evidence. No safe authenticated transaction was executed in Phase 26 because no isolated test identity/workspace and approved non-destructive transaction target were available.

Required owner action:

- Provide a disposable test identity and designated workspace, or an isolated staging deployment.
- Grant read-only Lambda/IAM/CloudWatch inspection and transaction-test access without broadening production permissions.
- Execute one authorized read and one controlled mutation, then negative tests for an unauthorized role, foreign organization/branch, and revoked membership with database-state assertions.

No IAM, Lambda configuration, production data, or deployment was changed.

## Oracle VM recovery and host verification

**Status: BLOCKED**

The previously recorded Oracle Console attempt failed DNS resolution for the Mumbai console endpoint. No SSH key, VPN path, or alternate console session was supplied, so host identity, services, ports, logs, firewall state, and upload processing remain unverified.

Required user action:

1. Restore Oracle Console access for the tenancy/region containing `InsightFlow-Storage`, or provide an approved existing SSH/VPN recovery path and username (never send a private key in chat).
2. Confirm the VM and boot volume are running.
3. After access is restored, run read-only checks: `hostnamectl`, `systemctl --type=service --state=running`, `ss -lntup`, `df -h`, `free -h`, `sudo ufw status` (or the platform firewall equivalent), and sanitized application logs.
4. Do not change ingress, SSH configuration, services, or volumes until recovery is independently confirmed and explicitly approved.

## Endpoint inventory

No endpoint classification changed. The inventory remains:

- Verified: 5
- Partially Verified: 92
- Unverified: 86
- Total: 183

The 25 passing tests are broad integration evidence and do not independently satisfy every endpoint's HTTP-level evidence requirements; therefore no unsupported upgrades were made.

## Regression and release decision

| Gate | Status | Evidence | Remaining action |
|---|---|---|---|
| Public website | VERIFIED | Prior availability evidence remains valid | Continue normal availability monitoring |
| Local application/RBAC | VERIFIED | Existing disposable PostgreSQL/Auth, HTTP, mutation and adversarial evidence | Rerun only when code changes invalidate evidence |
| PostgreSQL integration tests | VERIFIED | `tests/test_authz_assignment_index_postgres.py`: 25 passed, 0 failed, 0 skipped | Preserve isolated CI execution |
| Supabase hosted runtime | PARTIALLY VERIFIED | Read-only hosted catalog evidence | Run approved synthetic hosted runtime tests |
| AWS authenticated transaction | PARTIALLY VERIFIED | Lambda identity/image/IAM inspection | Execute safe authenticated and denied transactions |
| Oracle host verification | BLOCKED | Console DNS/access failure previously recorded | Restore console or approved SSH/VPN recovery |
| Full platform readiness | NOT VERIFIED | Mandatory external gates remain open | Close all three external gates and obtain approval |

Production recommendation: **NO-GO for full platform readiness**. The public website may remain available, but management and other sensitive functionality must remain subject to the existing authorization restrictions until hosted Supabase, deployed AWS transaction, and Oracle recovery evidence are independently obtained.
