# Authorization reconciliation and rollback

Review only. No production application or ledger edits authorized. Use the same stable role and search path for catalog comparisons. The approved operator must have a verified restore point, schema export, ACL and default-ACL snapshot by grantor, and change window before starting. Do not put these exports in Git.

## History evidence

The application runner locks and uses the full SQL file stem as its version. Supabase keeps its own timestamp ledger. Similar names do not establish identical SQL or prove manual application.

| File | Evidence from the read-only comparison | Disposition |
|---|---|---|
| 0042 | Supabase diagnostic_admin, three matching diagnostic tables | Missing application record |
| 0043 | Supabase company admin entry, two matching tables | Missing application record |
| 0044 | Supabase backend events entry, matching final events table | Missing application record |
| 0045 | Supabase error stack entry, error_stack present | Missing application record |
| 0046 | Neither ledger, nine of ten named relations still had effective client TRUNCATE | Treat as pending. Do not assume the tenth was changed by this migration |
| 0047 | Supabase upload reservations entry, matching table including multipart_id | Missing application record |
| 0048 | Application entry dated 2026-12-12, matching opt-out table | Preserve existing entry |
| 0049 | No application record or new scope and expiry columns observed | Pending. Inspect storage and grant policies before any rollout |
| 0050 | Proposed in this draft | Pending after 0049 |

Git history for 0046 starts at 1fa195213 on 2026-12-07, before 0048 at 262cffc85. The 0048 entry alone cannot prove a complete run. Possible explanations include a separate deployment path or subsequent history changes. No operator attribution or reason for the omission is established. Preserve all unmatched historical versions. Never insert a version solely because an object exists.

## Preflight and stop conditions

1. Review both ledgers, including duplicate names, timestamps and full versions. Compare tools/compare_authorization_schema.sql on the target and a clean local chain. Eight relations matched in the observed comparison for column types, nullability, defaults, primary, unique, check and foreign-key definitions, index definitions and RLS flags. This does not prove equivalence of triggers, ACLs, policy expressions, historical DDL or data. Compare those separately using tools/verify_application_privileges.sql and the migration files.
2. Stop on drift, unreviewed objects, missing dependencies, changed ownership, unexpected parent roles or unrecognized policy definitions. Use a targeted forward repair after review. Never drop data to align the histories.
3. Rehearse on a private staging copy. Review existing scoped grants and plan reissuance of legacy delegations with known issuers. Check 0049 columns and both named policies, including any prior definitions. Check PostgreSQL version, active roles, object owners and grantors for 0050. Verify that each listed relation belongs to this application. Check all other application schemas for separately created objects. The connected role does not control provider-owned creator defaults. Obtain provider assistance for those. A schema-specific default revoke cannot cancel global grants.
4. Only after separate approval use the locked application runner with the reviewed tree and reviewed pending set. Expected missing files are 0042 through 0047, 0049 and 0050. Review and rehearse even the conditional CREATE and ALTER statements and their privilege side effects first. Runner transactions commit per file. Record progress after each boundary and pause on a mismatch. Do not backfill the ledger independently.
5. Validate all effective permissions, creator-specific future table and sequence defaults, existing signin and management behavior, worker operations, archive operations, and failure handling on a staging copy. Verify an empty pending set on rerun. Do not release dependent backend code before schema verification.

## Service access

firebase_authz/supabase_admin.py uses privileged Auth administration for invitations, account lookup and account removal. dataset_storage/provider.py uses the Storage API for archive upload, download, list and removal when enabled. These operations do not establish any need for public table TRUNCATE, REFERENCES, TRIGGER or MAINTAIN. The service role bypasses RLS. Protect server credentials and preserve provider-owned grants. Migration 0050 conservatively retains ordinary service reads and writes and service sequence grants for compatibility. This does not certify that every retained privilege is necessary. SQLAlchemy connections and the scoped worker are separate identities. Audit the effective runtime role and integrations before narrowing DML.

## Rollback

- 0042–0048 reconciliation. On error stop the runner. Preserve earlier committed rows and objects. Compare the failed version with the snapshot and remediate forward. Do not delete historical entries, roles or tables.
- 0049. Roll back dependent application code first. Keep nullable columns and recorded values. Maintain denial for unverified issuers. Review active grants and any expiry dependency before returning to an older reader. If policy compatibility fails, prefer pausing the affected operation. Restore only reviewed prior policy definitions or narrower equivalents through a new transactional migration. Re-test storage restrictions and expiry before enabling traffic.
- 0050. Roll back the failing transaction where possible. For a committed change identify the exact affected operation, object, owner and role and restore only independently justified access in a separate reviewed migration. Treat defaults and existing ACLs separately. Do not restore a blanket ALL or client administrative privilege. Recheck effective and inherited access and test newly created objects for each authorized creator.
