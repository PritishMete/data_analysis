# InsightFlow Production Security Phase 28

Previous commit: `d97021a0cb18c9dbc86e82ef38b556d1f330b2aa`  
Branch: `codex/database-privilege-reconciliation`

## Executive summary

Phase 28 reviewed the existing provider evidence, endpoint inventory and deployment configuration. No new authorized hosted runtime access or disposable AWS transaction identity was available in the repository environment, and Oracle access remains blocked. No production changes were made and no endpoint classifications were changed.

The local PostgreSQL evidence remains valid but cannot substitute for hosted Supabase, deployed AWS, or Oracle host evidence. Full platform readiness remains **NO-GO**.

## Blocker-to-provider mapping

- Supabase-dependent endpoints: database/RLS-backed management, dataset, sharing, membership, grant, publication and profile routes. Required missing evidence is hosted authenticated positive/negative execution and state assertions.
- AWS-dependent endpoints: deployed FastAPI/Lambda API requests and any production transaction path. Required missing evidence is a synthetic identity/workspace and authorized/denied deployed requests.
- Oracle-dependent endpoints: Oracle upload/storage lifecycle and any VM-hosted service. Required missing evidence is console or approved SSH/VPN recovery and read-only host inspection.
- Provider-independent local evidence: the existing disposable PostgreSQL, HTTP and adversarial suites remain reproducible and green where previously recorded.

## Supabase hosted authorization

**Status: PARTIALLY VERIFIED**

Existing read-only catalog inspection and migration review remain the only hosted evidence. No new hosted runtime transaction was performed in Phase 28 because no isolated staging identities and mutation-safe test records were authorized. The following remain unproven in the hosted execution context:

- JWT identity propagation into RLS policies;
- organization and branch isolation for authenticated roles;
- suspended/revoked membership behavior;
- unauthorized INSERT/UPDATE/DELETE side-effect isolation;
- service-role versus ordinary-user execution boundaries;
- hosted rollback behavior.

Required owner action: provide an isolated staging project (or explicit non-production project approval), non-production identities for Owner/Branch Head/Manager/Team Lead/Employee/Viewer, and read-only catalog access plus permission to create/remove synthetic records. Capture sanitized responses and before/after state; do not use production records.

## AWS backend and transaction verification

**Status: PARTIALLY VERIFIED**

Previously recorded Lambda identity, Sydney region, image tag/digest, Function URL configuration and execution-role inspection remain configuration evidence. No end-to-end authenticated transaction was executed. Health or invocation success alone does not prove authorization.

Required owner action: provide a disposable test identity and designated workspace or isolated staging deployment, plus read-only IAM/CloudWatch inspection. Execute an authorized read and controlled mutation, then denied-role, foreign-organization, foreign-branch and revoked-membership requests. Assert no denied side effects. Do not broaden IAM or mutate real customer data.

## Oracle infrastructure

**Status: BLOCKED**

No new Oracle access condition was available. The previous console attempt failed DNS/access resolution; no approved SSH key, VPN or alternate console path is available. `data_analysis_backend`, `insightflow-admin-gateway`, the previously recorded gateway IPs, service health, listening ports, TLS, tunnel configuration and upload lifecycle therefore remain unverified.

Required user action: restore Oracle Console access for the relevant tenancy/region, or provide an approved existing SSH/VPN path and username (never a private key). After access is restored, run read-only `hostnamectl`, `systemctl --type=service --state=running`, `ss -lntup`, `df -h`, `free -h`, firewall status and sanitized logs. Do not change firewall, SSH, services or volumes without approval.

## Cross-provider consistency

The established architecture remains: Flutter/server-driven `ui_policy` is not an authorization boundary; FastAPI and database controls are authoritative; Lambda configuration inspection does not establish runtime authorization; local PostgreSQL evidence does not establish hosted provider behavior. No contradictory new behavior was observed, but the external layers remain insufficiently evidenced.

## Runtime and regression evidence

No new provider runtime tests were executed. Existing local evidence remains:

```text
python -m pytest tests/test_authz_assignment_index_postgres.py -q --tb=short
25 passed, 0 failed, 0 skipped, 0 errors (fresh disposable PostgreSQL 16 runs in Phases 26–27)
```

This result is local/disposable evidence only. It does not upgrade the endpoint inventory.

## Endpoint inventory

No classifications changed:

- Verified: 5
- Partially Verified: 92
- Unverified: 86
- Total: 183

No endpoint was promoted from configuration inspection or local-only testing.

## Release gate

| Gate | Status | Evidence | Remaining action |
|---|---|---|---|
| Public website | VERIFIED | Prior availability evidence | Continue monitoring |
| Local application/RBAC | VERIFIED | Disposable PostgreSQL/Auth, HTTP and adversarial evidence | Rerun when affected code changes |
| Supabase hosted runtime | PARTIALLY VERIFIED | Read-only catalog evidence | Execute approved hosted runtime tests |
| AWS backend/transactions | PARTIALLY VERIFIED | Lambda identity, image and IAM inspection | Execute safe authenticated and denied transactions |
| Oracle infrastructure | BLOCKED | Prior console access failure | Restore console or approved SSH/VPN recovery |
| Full platform readiness | NOT VERIFIED | Mandatory external gates remain open | Close all external gates and obtain approval |

Production recommendation: **NO-GO for full platform readiness**. Keep the public website available, while management and sensitive workflows retain existing restrictions pending independent hosted evidence.
