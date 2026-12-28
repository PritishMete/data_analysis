# Production Security Phase 21

Reviewed commit: `600dfb5c06435ac1c12295cb17b0ff78e9df1000`  
PR #412 remains draft and unmerged.

## Adversarial assessment

The disposable PostgreSQL environment was used to challenge concurrency, replay, revocation, scope and privilege boundaries:

```text
python -m pytest tests/test_authz_assignment_index_postgres.py -k "diagnostic_http_claim_is_single_winner or inherited_privilege_aborts or revocation_and_membership_rollback or invitation_role_and_organization_boundaries or copy_delegation_requires_live_issuer or directory_http_role_transitions" -q --tb=short
```

Result: **6 passed, 19 deselected in 26.93s**.

The failed-attack cases covered duplicate diagnostic claims, inherited privilege escalation, revocation rollback, invitation organization/role substitution, stale delegation issuer/recipient scope and role/branch/workspace manipulation. No bypass was reproduced. Protected database state remained unchanged on denied or rolled-back operations.

## Evidence quality and inventory

Previous Verified rows were not downgraded because their public-contract evidence remains valid. No new rows were promoted from shared helpers or service-only evidence.

| Classification | Count |
|---|---:|
| Verified | 5 |
| Partially verified | 92 |
| Unverified | 86 |
| Total | 183 |

The inventory remains the source of truth for each endpoint’s remaining scope, ownership and side-effect gaps.

## Cross-layer and external findings

Local FastAPI, PostgreSQL ACL/RLS and session evidence is consistent for the exercised paths. Hosted Supabase defaults and provider behavior, deployed AWS authenticated transactions and Oracle SSH/upload infrastructure were not available for adversarial testing. These remain external blockers, not failed local controls.

No Critical or High vulnerability was reproduced. No code or production infrastructure change was made. Public availability remains **GO**; full production readiness remains **NO-GO**.
