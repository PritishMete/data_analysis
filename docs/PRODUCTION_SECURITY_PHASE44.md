# InsightFlow Production Security Phase 44

Starting commit: `0db43db5da0a2b3510dae04c32bc97dc10081fb7`  
Branch: `codex/database-privilege-reconciliation`

## Executive assessment

The repository has a coherent Supabase/FastAPI/PostgreSQL RBAC architecture with organization and branch scope, membership status, ownership/grant workflows, and disposable PostgreSQL integration fixtures. The local evidence is meaningful but incomplete: the inventory remains 5 Verified, 92 Partially Verified and 86 Unverified. The inventory itself records evidence expectations rather than certification; most rows still lack complete positive, negative, reassignment/revocation and side-effect assertions.

No runtime code was changed in this assessment. No hosted systems or production resources were modified.

## Architecture findings

- Authentication is Supabase-backed and route handlers commonly resolve identity before calling service/provider authorization.
- Scope is represented through organizations, workspaces/branches, memberships and organizational assignments; database tables and migration tests enforce constraints and privilege reconciliation locally.
- Dataset workflows include ownership, grants, working copies, proposals and publication transitions. Existing tests cover important transitions but explicitly list reassignment, concurrent operations, hosted storage and grant-withdrawal gaps.
- Administrative diagnostics use a separate admin-allowlist/support-scope boundary. Local PostgreSQL evidence covers owner/manager/foreign-organization behavior, but support-branch reassignment remains open.
- Suspension/revocation and transaction rollback have local regression evidence; stale-session and hosted execution-context behavior remain external or incomplete.
- Flutter/server `ui_policy` is not treated as authorization evidence; backend and database enforcement remain the release gates.

## Inventory assessment

All 183 records in `docs/HTTP_AUTHORIZATION_INVENTORY.md` remain the source of truth. No classifications were changed.

| Classification | Count | Main missing evidence |
|---|---:|---|
| Verified | 5 | Public metadata/liveness contracts only |
| Partially Verified | 92 | Endpoint-specific role/scope permutations, reassignment, revocation, concurrent effects or hosted behavior |
| Unverified | 86 | No meaningful mapped workflow assertion or database side-effect evidence |
| Total | 183 | — |

Representative open areas include AI routes, upload/export paths, invitation and delegation variants, file/storage integration, administrative event creation, report/download routes, and hosted provider execution. Existing inventory rows contain the exact route-level missing scenarios and should drive execution rather than a new endpoint list.

## Prioritized completion roadmap

### Priority 0 — critical security assurance (estimated 24–40 hours)

1. Complete cross-organization and cross-branch negative tests for management, dataset grants, exports and administrative routes.
2. Exercise role mutation, self-promotion, assignment manipulation and support-admin boundaries with database snapshots before/after denied writes.
3. Add concurrency/replay tests around approval, delegation, revocation and publication transitions.

Acceptance: every tested mutation has authorized success, unauthorized denial, unchanged protected state and regression coverage; no confirmed bypass remains.

### Priority 1 — core RBAC enforcement (estimated 32–48 hours)

1. Reconcile role/permission derivation across `firebase_authz/routes.py`, provider/service modules, management domains and migrations.
2. Close membership lifecycle gaps for suspended, revoked, inactive and reassigned principals.
3. Complete ownership, grant withdrawal, sharing and storage metadata checks for managed datasets and uploads.
4. Review SECURITY DEFINER/search-path/grant behavior in hosted staging when access exists.

Acceptance: backend and database decisions agree for each tested operation; role changes take effect without stale authorization; RLS/ACL evidence is independently recorded.

### Priority 2 — endpoint runtime verification (estimated 80–120 hours)

The 92 partially verified endpoints should be completed first, grouped by router and fixture family. Then process the 86 unverified endpoints by risk. Each endpoint needs actual route invocation, positive/negative role and scope cases, resource-ID manipulation where applicable, and database/response assertions.

Acceptance: exact pytest node IDs, route execution evidence, state assertions and explicit residual limitations for all 183 records. No shared-helper promotion.

### Priority 3 — integration and release verification (estimated 24–40 hours plus access wait)

Hosted Supabase RLS/runtime transactions, AWS authenticated deployed transactions, and Oracle host/upload verification remain external gates. They require authorized isolated identities/resources, provider access and safe test windows; repository changes alone cannot close them.

## Completion estimate

| Workstream | Estimate |
|---|---:|
| Remaining implementation/remediation | 56–88 engineering hours |
| Local runtime verification | 80–120 engineering hours |
| Hosted verification/release readiness | 24–40 engineering hours, plus access scheduling |
| Overall | 160–248 hours (20–31 working days; roughly 4–7 calendar weeks for one engineer) |

These are planning estimates, not completion claims. Provider credentials, isolated hosted environments and Oracle access are external dependencies.

## Phase 45+ roadmap

1. Batch high-risk partially verified mutation endpoints using existing PostgreSQL fixtures.
2. Add endpoint-specific tests for remaining administrative, export, sharing and membership routes.
3. Reconcile database grants/RLS and rerun affected regressions.
4. Execute hosted Supabase and AWS tests only in authorized isolated environments.
5. Complete Oracle recovery and backend verification.
6. Recalculate endpoint classifications and conduct an independent release review.

## Release decision

Public/local application functionality may remain operational, but full production readiness is **NO-GO**. Critical endpoint evidence gaps and mandatory hosted Supabase, AWS and Oracle verification remain unresolved.
