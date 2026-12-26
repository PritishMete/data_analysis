# Production Security Phase 6

Reviewed commit: `3031f43d97e89cb3ee6219bafef44d1102779f8c`  
Branch: `codex/database-privilege-reconciliation`  
PR #412 remains draft, open and unmerged.

## Phase 5 disposition

The pinned disposable PostgreSQL/Auth run passed its ACL, session, logout, refresh, scope, membership, dataset, proposal, publication and working-copy checkpoints. Those results remain valid for the disposable environment. They do not prove hosted Supabase or production readiness.

## Staging and default privileges

No separate Supabase staging project/backend was identifiable from the repository or connected consoles. Production was not substituted. Therefore the forward ACL script, rollback, default-privilege probes and newly-created-object tests were not executed against staging.

Required external inputs are a non-production Supabase project, isolated backend, owner/catalog connection, non-production Auth keys, disposable identities and permission to run the exact forward/verify/rollback scripts. Provider-owned creator defaults and PUBLIC routine defaults require project-owner/provider intervention. This blocker is **Blocked by external dependency**.

## RBAC coverage

The authoritative 183-entry inventory remains:

| Status | Count |
|---|---:|
| Verified | 5 |
| Partially verified | 91 |
| Unverified | 87 |

Local workflow evidence covers representative positive and negative cases for owners, branch-scoped managers/leads, employees, suspended/removed/reassigned users and external access. The remaining 87 endpoints still lack complete positive, negative, scope and side-effect evidence. They remain **Unverified**. No endpoint was promoted based only on authentication middleware or an isolated 401/403.

## AWS and Oracle

AWS console evidence remains positive but incomplete: Lambda is operational, application authentication is enabled, and the observed execution role is bounded. A complete authenticated transaction, complete resource-policy review and independent image provenance check remain **Partially verified**.

Oracle console evidence still shows internet-wide TCP/22 for `InsightFlow-Storage`. Host-level SSH configuration and a tested recovery path are unavailable. No network change was made. This is **Blocked by external dependency**.

## CI and regression evidence

The current PR checks are green:

* Backend regression shards 1–4: passed.
* Backend foundation, managed-dataset and authorization PostgreSQL integration: passed.
* PostgreSQL security integration and handoff: passed.
* Flutter tests, web tests, web build and Management Cell regression: passed.
* Security scan, Gitleaks, OSV and Python dependency audit: passed.
* Context-state, query-history, detail-upload and compile checks: passed.

The run is recorded by GitHub Actions run `51895991286` and its associated security/build runs. “Supabase Preview” and compile preview jobs were skipped by workflow conditions, not counted as passes.

## Required approvals

1. Provision and authorize isolated Supabase staging.
2. Approve the browser ACL migration only after staging forward/verify/rollback evidence.
3. Obtain provider-owner handling for default privileges and leaked-password protection.
4. Complete the 87 remaining endpoint workflow assertions.
5. Authorize an AWS authenticated transaction test using a disposable account.
6. Establish Oracle console/key/VPN recovery before narrowing SSH ingress.

## Final release decision

| Area | Decision |
|---|---|
| Public website availability | **GO** |
| Normal authenticated users | **NO-GO** for security sign-off |
| Supabase privilege security | **NO-GO** |
| Management RBAC | **NO-GO** |
| AWS Lambda security | **NO-GO** pending transaction evidence |
| Oracle SSH security | **NO-GO** |
| Full production readiness | **NO-GO** |

No production SQL, IAM, Oracle networking, user data, authentication settings or deployment was changed. The remaining blockers cannot be closed honestly without the isolated staging and owner-controlled evidence listed above.
