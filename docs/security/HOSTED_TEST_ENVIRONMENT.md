# Hosted Test Environment Preparation

This procedure prepares isolated hosted verification without touching production.

## Environment guard

Before any future provisioning adapter is enabled, all of the following are mandatory:

- `HOSTED_TEST_ENV` is `staging`, `development`, or `test`.
- `HOSTED_TEST_PROJECT_REF` is present and is not the production project `zfdgwnipdyrpbardqoql`.
- `HOSTED_TEST_PROJECT_REF` appears in `HOSTED_TEST_PROJECT_ALLOWLIST`.
- The owner explicitly approves creation and cleanup of synthetic identities and records.

Run the non-mutating plan:

```text
python -m scripts.security.hosted.fixtures --plan
```

The command emits `BLOCKED` unless the target is positively identified and allowlisted. It never creates users, organizations, branches or records.

## Identity matrix

The planner creates deterministic plans for existing roles only: Organization Owner, Branch Head, Manager, Team Lead, Employee, External Viewer, Suspended and Revoked. Each identity is scoped to synthetic organization `synthetic_org_a`, branch `branch_a`, and team `team_a`; actual provisioning requires an approved staging adapter and non-production Auth configuration.

## Safe execution sequence

1. Owner identifies or creates an isolated free staging project outside the production project.
2. Owner adds its project reference to the protected CI secret/variable allowlist.
3. Apply repository migrations only to that staging project.
4. Provision synthetic identities with non-personal addresses and record the run ID.
5. Execute hosted RLS/API tests with positive and negative assertions.
6. Snapshot before/after state for denied writes.
7. Remove all synthetic records and identities using the same run ID.
8. Preserve sanitized evidence; never store tokens or passwords.

AWS requires an equivalent isolated function/database path and test workspace before any transaction test. Oracle requires a recovered console or approved SSH/VPN path; no host mutation is part of this preparation.
