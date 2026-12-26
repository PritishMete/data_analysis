# Production Security Phase 4

Reviewed branch: `codex/database-privilege-reconciliation`  
Reviewed commit: `16764487a4db372ee5f10aa9ee81fbb2b1ad0af2`  
PR #412 remains open and unmerged.

## Revalidation summary

Phase 3 findings remain materially current. The hosted catalog evidence still identifies 50 RLS-enabled public tables, 42 without policies, 31 of those with browser-role grants, 32 tables with excessive browser privileges, and seven sequences with browser privileges. No production SQL, IAM, Oracle networking, or deployment change was made.

## Supabase remediation

The reviewed forward and rollback scripts remain approval-only manual artifacts. They cover the 32 tables and seven sequences from the verified snapshot, preserve authenticated SELECT on `dataset_authorization` and `resource_grants`, and reject ACL drift, unexpected ownership, client inheritance, and new client policies. They do not cover provider-owned default privileges or non-public provider objects.

The focused ACL test was attempted locally but skipped because this workstation has no configured disposable PostgreSQL test database. The broader disposable session runner reached its ACL checkpoint, then could not complete the session fixture in this environment because the runtime dependencies/container setup were unavailable. This is an environment limitation, not a passing hosted validation result.

### Staging access required

* Separate Supabase staging project and isolated backend deployment.
* Staging database owner connection for catalog and default-ACL snapshots.
* Non-production Auth keys and disposable test identities.
* Permission to run the forward and rollback scripts in staging.
* A staging service account for dataset and RPC workflow checks.

## RBAC matrix status

The 183-entry inventory remains:

| Classification | Count | Evidence |
|---|---:|---|
| Verified | 5 | Deliberately public metadata/liveness contracts |
| Partially verified | 91 | Selected real workflow assertions and negative checks |
| Unverified | 87 | No complete workflow and side-effect assertion |

Local evidence covers anonymous denial, foreign workspace denial, reassignment, downgrade, suspension and removal for selected management workflows. It does not establish all 183 endpoints or hosted Supabase/RPC behavior. No unverified endpoint was promoted to Verified.

## AWS Lambda

Current console evidence confirms the function is running in `ap-southeast-2`, uses x86_64, 2048 MB, a 15-minute timeout, and a `NONE` Function URL with application authentication required. The Lambda trust policy is limited to `lambda.amazonaws.com`; the observed role has the basic logging policy and a scoped Step Functions policy. CloudWatch showed 52 invocations and zero errors in the sampled three-hour period. A complete authenticated transaction, resource-policy review and independent image-to-commit provenance check remain outstanding. No IAM or Lambda configuration was changed.

## Oracle VM

The Oracle console shows one running `InsightFlow-Storage` VM in the root compartment and an internet-wide TCP/22 security-list rule. Host-level SSH methods, keys, services, ports, patch status, logs, tunnel state and production responsibility remain unverified because only console evidence was authorized. No network or host changes were made.

## Code and test changes

No new application authorization code was required by this revalidation. Existing scripts and tests were preserved. The attempted local commands and results are recorded here rather than overstating coverage:

* `python -m pytest tests/test_authz_assignment_index_postgres.py -k reviewed_browser_acl_roundtrip -q` — 1 skipped, 24 deselected; no disposable database configured.
* `python tools/local_session_check.py` — ACL checkpoint passed, session fixture did not complete because the local dependency/container environment was unavailable.
* Direct collection of `tools/local_session_case.py` — blocked by missing local `fastapi` dependency.

## Exact changes requiring approval

1. Run `tools/production_review/browser_acl.sql` once in isolated staging, validate the catalog, application workflows and rollback, then approve a controlled production execution.
2. Separately reconcile provider-owned `ALTER DEFAULT PRIVILEGES` through the Supabase project owner/provider.
3. Restrict Oracle SSH to an approved administrator IP or VPN only after key-based recovery and console access are tested.
4. Complete authenticated AWS transaction and resource-policy verification.
5. Complete the remaining 87 endpoint workflow assertions with side-effect checks.

## Release decision

| Area | Decision |
|---|---|
| Public website availability | **GO** |
| Normal authenticated users | **NO-GO** for unrestricted security sign-off |
| Supabase privilege security | **NO-GO** |
| Management RBAC | **NO-GO** |
| AWS Lambda security | **NO-GO** pending remaining evidence |
| Oracle SSH security | **NO-GO** |
| Full production readiness | **NO-GO** |

The public site remains online. No production change was executed. The next safe step is to provision isolated staging and repeat the exact forward, verification and rollback sequence there.
