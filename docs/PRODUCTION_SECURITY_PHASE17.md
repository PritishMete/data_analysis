# Production Security Phase 17

Reviewed commit: `d5636bf0977afda914031b79317493b0d0d9a83a`  
PR #412 remains draft and unmerged.

## Endpoint evidence expansion

The existing `test_directory_http_role_transitions_and_scope` test was reviewed as endpoint-specific evidence for six registered GET routes: management assignments, audit, locations, overview, people and sections. It uses real FastAPI routing, disposable PostgreSQL, the actual management router and live role/assignment changes. It asserts positive owner/branch-head/manager/team-lead responses, anonymous denial, foreign-workspace denial, disabled-member denial, scoped payload identifiers and audit event visibility.

The inventory now records those exact test assertions and remaining employee/viewer permutations. They remain **Partially verified** because those additional applicable role scenarios and some side-effect cases are not yet covered. No unsupported Verified promotion was made.

## Current inventory

| Classification | Count |
|---|---:|
| Verified | 5 |
| Partially verified | 92 |
| Unverified | 86 |
| Total | 183 |

No new vulnerability was reproduced. No speculative code change was introduced. Existing Phase 15 evidence remains valid: 25 passed, 0 failed, 0 skipped.

## Remaining blockers

Hosted Supabase RLS/ACL/default-privilege verification, AWS authenticated deployed transaction evidence and Oracle SSH recovery remain external release blockers. No production SQL, IAM, Oracle networking, authentication, data or deployment changes were made.

Public website availability remains **GO**. Management security sign-off and full production readiness remain **NO-GO**.
