# Production Security Phase 12

Reviewed commit: `93df87bfc20978935798a7382e042fe65e0ca888`  
PR #412 remains draft and unmerged.

## Disposable database investigation

The Phase 11 skip was caused by `tests/test_employee_profiles.py` requiring `DATABASE_URL`, while the normal disposable harness supplies `AUTHZ_TEST_DATABASE_URL` and initializes its schema inside its own process.

I started an isolated PostgreSQL 16 container and supplied both test URLs. The profile suite no longer skipped, but a bare container failed migration initialization because Supabase-managed prerequisites were absent (`auth.uid()`, `storage.objects`, and related provider objects). The repository’s own PostgreSQL fixture defines those prerequisites before running migrations; the standalone profile invocation does not. This produced 9 genuine setup failures and 2 passing tests, all on `UndefinedTable: identity_bindings` after migration setup aborted. The container was removed afterward.

This is a test-fixture wiring limitation, not evidence of an authorization bypass. No production database was contacted.

## Runtime coverage

The Phase 9 disposable harness remains the valid runtime security evidence and continues to cover dataset, grant, proposal, publication, working-copy, membership, reassignment, suspension, removal, logout and refresh behavior. No endpoint was promoted from this failed standalone setup.

Inventory remains 5 Verified, 92 Partially verified and 86 Unverified.

## Required fixture repair

The profile suite needs to reuse the existing PostgreSQL fixture setup that creates `auth.uid()`, `auth.users`, `storage.buckets`, `storage.objects`, required roles and applies migrations before calling `register_organization`. It must also fail closed when `DATABASE_URL` is not a loopback/disposable URL. This repair should be made in test infrastructure only, then rerun the profile and employee-management suites.

## External blockers

Hosted Supabase staging, provider-owned defaults, AWS authenticated transaction access and Oracle SSH recovery remain unavailable. No production SQL, IAM, Oracle networking, authentication, data or deployment changes were made.

## Release decision

Public website availability is **GO**. Supabase privilege security, management RBAC, AWS transaction security, Oracle SSH security and full production readiness remain **NO-GO** until the fixture is repaired and hosted evidence is obtained.
