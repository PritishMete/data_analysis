# Production Security Phase 14

Reviewed commit: `602645b2c9956bb56792339e491c5e49614b5cc6`  
PR #412 remains draft and unmerged.

## HTTP integration evidence

The existing FastAPI integration architecture was reused. A pinned disposable PostgreSQL 16 container was started, the repository fixture initialized Supabase-compatible schemas and migrations, and the real `management_routes` router was mounted in `TestClient`.

Command:

```text
python -m pytest tests/test_authz_assignment_index_postgres.py -k directory_http_role_transitions_and_scope -q --tb=short
```

Result: **1 passed, 24 deselected in 10.82s**.

`test_directory_http_role_transitions_and_scope` exercised actual HTTP management routes while changing the same identity's role, branch and membership state. It asserted authorized responses, anonymous denial, foreign-workspace denial, disabled-member denial and current-scope behavior. The disposable database was removed after the run.

Phase 13 profile tests also remain green at 11 passed using the shared fixture, but those tests are service/domain calls and are kept separate from HTTP evidence.

## Inventory status

No endpoint was promoted solely from shared middleware or the single HTTP test. The inventory remains 5 Verified, 92 Partially verified and 86 Unverified. The HTTP test provides route-specific evidence for the management transition family, but additional endpoint-specific positive, negative and side-effect assertions are still needed before upgrading individual rows.

## Defects and changes

No reproducible authorization defect was found in this HTTP run. No speculative application code change was made. Existing Supabase authentication, RBAC, RLS/ACL and `ui_policy` behavior were preserved.

## Remaining blockers

Hosted Supabase staging and provider defaults remain unavailable. AWS authenticated Lambda transaction evidence is still missing. Oracle SSH recovery and restricted-ingress approval remain outstanding. No production SQL, IAM, Oracle networking, authentication, data or deployment change was made.

Public website availability remains **GO**. Full production readiness remains **NO-GO**.
