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

### Read-only 0046 recheck

The ten relations exist. Effective client TRUNCATE persists on dataset_authorization, dataset_change_proposals, identity_bindings, member_roles, organization_members, organizational_assignments, resource_grants, working_copy_assignments and working_copy_authorization. Only manager_dataset_upload_grants lacked it. No PUBLIC TRUNCATE entry or parent membership for anon, authenticated or service_role explained these results. Repeat tools/verify_0046_and_defaults.sql with the membership and effective privilege checks before any release. The intended end state is absent. Neither omission nor later regrant can be distinguished without archived deployment logs or a checksum-bearing manifest. Keep provenance unresolved.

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

## Specific 0046 decision and creator defaults

The [0046 introduction](https://github.com/PritishMete/data_analysis/commit/1fa195213) precedes [0048](https://github.com/PritishMete/data_analysis/commit/262cffc85). The live application ledger contains 0048 but neither ledger supplies an equivalent 0046 entry. All ten 0046 relations exist. All lacked explicit PUBLIC TRUNCATE, but only manager_dataset_upload_grants lacked effective TRUNCATE for both clients. Therefore the intended end state is absent. This is not proof of a partially committed migration. Its single DO block is transactional and tests the final effective grants. Historical execution followed by grants, a different deployment path and omission cannot be distinguished without archived change logs. No DDL creating tables or columns is expected from 0046.

Have the release owner reconcile archived migration manifests and grant logs around the two commits. Do not guess a rename or assign a historical timestamp. Treat 0046 as outstanding even if the explanation cannot be recovered. Capture tools/verify_0046_and_defaults.sql before and after the rehearsal. Require ten present rows and all three client and PUBLIC checks false after 0046. Service TRUNCATE is outside the intent of 0046 and must be false after 0050. Run the original file twice only on disposable fixtures. Verify a second normal runner pass has no work. In production use only the reviewed runner after approval. If inherited rights cause an exception, stop and review the grantor. Never remove a shared role or fabricate a successful row. If reversal is justified, use a new reviewed grant limited to the necessary principal, operation and table from the pre-change ACL capture. Do not reverse unrelated grants or delete ledger entries.

### Who must act

- The application migration owner can restrict its own schema-specific grants. Migration 0050 handles table administrative actions and browser sequence access for controllable creators. It preserves ordinary DML and does not change routine execution. Check effective rights on objects and creator defaults independently.
- Both postgres and supabase_admin currently grant public-schema table DML and administrative rights, sequence SELECT, UPDATE and USAGE, and function EXECUTE to browser roles. Both also inherit PostgreSQL's global default PUBLIC function execution. A schema-specific revoke cannot remove a global grant. Future RLS cannot replace sequence or execution privileges. A default ACL is not evidence that a specific function is callable.
- Ask Supabase support to review creator defaults for supabase_admin. Request removal of unnecessary table TRUNCATE, TRIGGER, REFERENCES and PostgreSQL 17 MAINTAIN for browser and service roles, all browser sequence rights and explicit browser function EXECUTE for new public objects. Ask whether the provider can isolate public object creation or enforce explicit grants without changing internal Auth and Storage behavior. Do not impersonate the provider or alter ownership.
- For application routines, create and revoke PUBLIC, anon and authenticated EXECUTE in the same transaction before granting named callers. Explicitly set a trusted search path and schema-qualify object references. A global default change requires a separate impact review across schemas. For new browser tables, explicitly restrict DML and enable RLS before exposing them. Avoid a global DML revoke without an operation inventory.
- In a disposable staging environment, have each authorized creator create a table with an identity sequence and a harmless function within a transaction. Record current_user, ACLs and effective results using the final query in tools/verify_0046_and_defaults.sql, then roll back. Require no administrative table access for browser or service roles, no browser sequence access and no unintended function execution. For provider roles obtain this evidence from the provider. The current connected postgres identity cannot certify provider defaults.

## Reproducing the local session check

From the repository root with the backend test dependencies and local Docker available, run `python tools/local_session_check.py`. The launcher uses pinned Supabase Auth v2.180.0 and PostgreSQL 17 images, random local credentials, loopback ports and separate Auth and fixture databases. No hosted provider credentials are required. The gateway forwards the normal Auth user and key discovery requests to standalone Auth. The application router runs in a FastAPI test client with the normal Supabase verifier and disposable database sessions. The existing migration fixture resets the application test database only. Never point it at a hosted project.

Observed in the disposable run of tools/local_session_case.py at da3c89ff3cf13f5baa77c8d087110e70e4ad2fc0

1. Two real signups succeeded. The branch head could read management, create a section and revoke an invitation (200 each). Normal token rotation worked.
2. The organization owner changed the head's membership through the status API to suspended and then removed. For each state the prior token and the newly rotated token received 403 on all three operations. The test compared section names, invitation states and audit counts around the denied operations. Auth continued to issue tokens (200). The control owner retained management access and could refresh.
3. Separate provider logout returned 204 and subsequent refresh returned 400. The launcher reported cleanup. These results cover local workspace enforcement. Hosted configuration, other route families and account-wide session termination on membership changes remain unverified.

## Provider handoff checklist

- Run tools/verify_0046_and_defaults.sql and tools/verify_application_privileges.sql in read-only mode. Capture creator, grantor, grantee, object kind and schema including global defaults. For public tables and sequences the following query found explicit grants to the three client roles on 49 tables and seven sequences in aggregate, all owned and granted by postgres. These counts include ordinary grants. They do not indicate that every grant should be removed.

~~~sql
SELECT pg_get_userbyid(a.grantor) AS grantor, pg_get_userbyid(c.relowner) AS owner,
       c.relkind, count(DISTINCT c.oid) AS objects
FROM pg_class c CROSS JOIN LATERAL aclexplode(c.relacl) a
WHERE c.relnamespace = 'public'::regnamespace
  AND a.grantee IN ('anon'::regrole, 'authenticated'::regrole, 'service_role'::regrole)
GROUP BY 1,2,3;
~~~

- Have Supabase review supabase_admin as creator and grantor separately from postgres. Request before and after effective grants for new tables, sequences and functions, including PUBLIC and inherited rights. Include existing provider-owned objects in its review. The query above omits routines and internal schemas.
- Require staging evidence of Auth signup, refresh, Storage access under RLS and internal maintenance after any provider change. Retain the prior ACL snapshot for provider rollback. Restrict application changes to controlled creators and reviewed objects. Keep provider changes blocked until support supplies evidence.

## Follow-up after reconciling main e7f9714b

The GitHub path history for 0046 returned only 1fa1952138a160dbd376bc1ac31ceea0e06b8d25. At that SHA GitHub returned six successful CI runs, zero deployment records and no artifacts for [backend CI](https://github.com/PritishMete/data_analysis/actions/runs/47756142504). A CI run does not establish target database DDL. No additional deployment archive was available. The tracked 0047 through 0050 SQL files contain no subsequent broad GRANT ALL or GRANT TRUNCATE restoring these privileges. Optional expense migrations from main have independent entry points. Operator actions and provider changes remain unknown.

The catalog and two-ledger observations above come from the prior read-only session. The Supabase connector was unavailable for the follow-up. No newly attested target snapshot or isolated hosted staging project was available. Retain the historical blocker until an operator supplies dated preflight results and a matching deployment record or accepts the provenance exception. No replacement migration is proposed. The existing 0046 already checks the required effective result.

### Support request for the authorized project administrator

1. Supply redacted before and after outputs of tools/verify_0046_and_defaults.sql and tools/verify_application_privileges.sql, including the new membership and routine owner/grantor summaries. Preserve separate global and public rows. Record the operator, PostgreSQL major version and capture time privately.
2. Confirm which roles create application objects and whether provider defaults can be narrowed under the requirements above. Report provider-managed exceptions with affected services and required rights. The application team only handles its own migrations and grants.
3. Return transaction-scoped staging canary results for each creator, plus Auth and Storage smoke tests and a rollback plan. Require a separate review for PUBLIC function EXECUTE across schemas. No support request was sent and no ownership change is authorized.

## Disposable Auth follow-up at 33e4e2f0a78edcb7b9eca20ce8a820f7b9d9ab37

Run python tools/local_session_check.py. The gateway reuses a local HTTP transport while forwarding each request to real standalone Supabase Auth. No token verification or policy decision is stubbed. The report handler uses the normal middleware. Management and dataset routers run directly with their own authentication and authorization paths.

- A report returned the fixture bytes. Expiry denied access. Restoring validity allowed access. Removing the grant denied access. Restoring the grant allowed access again. All five responses preserved the file and checked database state. This does not establish a general filename-to-resource ownership guarantee.
- With the original session, moving the head to another branch changed visible locations. The old branch's section creation and invitation revocation were denied. The same denials held after returning to the original branch as data_analyst. In both states dataset detail, rows, profile, download, working-copy creation and deletion denied anonymous requests (401) and the authenticated actor (403). The test checks section names, invitation states, audit counts, dataset and working-copy authorization, grants and assignments, and asserts the storage provider constructor was never invoked. No live bucket or successful storage mutation was exercised. Role changes use committed fixture updates to isolate request-time resolution.
- After restoring the active branch head, all 360 middleware assertions and the active, suspended, removed, rotated-token, control user and explicit logout checks passed. Cleanup was reported. This is local evidence only.
- Recovery rehearsal in test_dataset_control_table_migration_removes_only_client_truncate recreated the earlier nine-table pattern, ran 0046 twice, verified zero effective client TRUNCATE on the ten relations after each run, rolled back the savepoint and verified the original pattern returned. No migration history was edited to represent historical application.

## Follow-up at main 9e773945ad72b25cf5e20defd06e74bca5f533b3

The one incoming Telegram commit changed no numbered SQL or authorization migration runner. The GitHub path history still returned only 1fa1952138a160dbd376bc1ac31ceea0e06b8d25 and the deployment API returned zero deployments at that SHA. The retained local privilege evidence lists the SQL file and no matching application entry. This session had no connected Supabase tool, database credentials for hosted verification or identified isolated staging project. The earlier two-ledger and nine-table findings above are historical observations. They were not refreshed from production.

The application owner should request the original deployment job ID, timestamp, database/project identity, executed SQL checksum, transaction outcome and any later grant logs. Without these, obtain explicit acceptance of unknown history before separately authorizing the existing transactional forward procedure. Never mark a historical version applied from a successful local test. The replay test ran in the combined suite. No new migration was added.

### Before and after provider review

Run tools/verify_0046_and_defaults.sql with a read-only connection and retain a redacted diff of both result sets. The new schema summary counts objects with any listed right, including inherited and PUBLIC rights. It covers public, auth, storage, realtime and supabase_migrations if present. The application operator may inspect only authorized catalogs. Ask provider support through the project's authenticated dashboard to supply results for any inaccessible role or schema and to review schema CREATE rights and provider defaults. Do not assume there is a dashboard toggle for provider-owned defaults.

- Expect no unintended public-schema CREATE, no effective browser TRUNCATE on the ten targets and no unintended application table administrative or browser sequence rights. Verify MAINTAIN separately on PostgreSQL 17. Inspect every remaining DML grant against its RLS contract. Counts alone cannot certify row filtering.
- Require a reason for every provider-managed exception. Leave internal Auth, storage, realtime, and migration ownership and grants with the provider. For existing routines examine PUBLIC EXECUTE as well as explicit and inherited rights. Repeat the transactional staging probes for each creator before approval. An absent relation or schema is missing evidence.
- Verify authentication, object access under RLS and provider maintenance before accepting any change. Require a reviewed rollback plan with original owner and grantor snapshots. No provider request was transmitted.

### Hosted staging prerequisites

Require a project explicitly identified as disposable staging, its nonproduction URL and publishable key, a designated tenant and two branches, isolated storage and a supported cleanup identity. Confirm production is excluded and that email, billing and external integrations cannot send live work. Use short-lived credentials supplied outside the repository. Never point the local reset fixture at a hosted database. Use a separate non-resetting client through a staging API configured for that project.

Create disposable owner, head, manager and viewer sessions. Record only sanitized request outcomes and state deltas. Repeat the local membership, grant, branch and refresh sequence including control requests and explicit logout. Compare stored rows, audit counts, and object versions before and after each denial. Remove accounts, grants and files, confirm cleanup and supply a dated project-specific result. Keep provider sign-out distinct from a workspace role change.

### Recheck at 2ab92d6b

The later Telegram change also introduced no SQL or migration-runner changes. The project includes a separate dataset_storage/copy_mandates.sql prerequisite outside the numbered migration chain. A clean local reset did not include this relation. The isolated Auth fixture explicitly installs the supplied file in its private test database. Before any approved rollout, check public.dataset_copy_mandates independently for existence, expected columns and keys, RLS and effective client grants. A missing table is a stop condition for copy controls. Do not infer target state from the local fixture or add a ledger row.

### Session and resource evidence

At a97e5cd94933a68bf5a0589808497602f38b7a1b test_session used local Supabase Auth sessions for an owner, a branch user whose assignment changed during testing, and a separate external viewer. The manager grant test verifies grant issuance and revocation, the manager's personal grant and upload scope, denied self-administration and audit changes. The viewer initially received 403 on original detail and CSV download, then 200 with the explicit read grant, then 403 after expiry and again after withdrawal. The head retained access. The viewer's copy and delete requests returned 403. Physical rows, versions, dataset metadata and authorization state stayed unchanged in those denials.

Conversation checks exercise update, read, summary, suggestions, snapshot, reset and restore against the real session store. Denied requests compared the session snapshot. Query history, SQL cache, memory and invalidation checks use real PostgreSQL tables, feedback, training exports and invalidation records. Anonymous and foreign-workspace denials were compared with the preceding database state. Those checks cover a single authorized resource in the local fixture. They provide no evidence of per-object isolation for other in-scope resources. Hosted storage and production authorization remain unverified.

## Read-only follow-up after merge 50af6b8a

**External blocker.** Rechecking the catalog and both ledgers found no application 0046 prefix or Supabase 0046 prefix or matching restrict_dataset_control name. Search of deployment records for introduction 1fa1952138a160dbd376bc1ac31ceea0e06b8d25 returned no deployment. These searches cannot rule out manual execution or a renamed entry. Obtain the original execution log and checksum tied to this project or follow the separately approved forward recovery procedure above. Preserve both ledgers.

All ten targets belong to postgres. Both client roles still had effective TRUNCATE on every target listed above except manager_dataset_upload_grants. No PUBLIC TRUNCATE or client parent membership explained the nine grants. Default ACLs for postgres and supabase_admin showed each creator as grantor, global PUBLIC routine execution and schema-specific public client grants including table administration (including MAINTAIN), sequence SELECT, UPDATE and USAGE, and routine execution. Provider administrator membership was absent. Ask support to review the provider creator separately, including Auth and Storage dependencies. Repeat the catalog queries after intervention and compare effective access on disposable newly created objects for each creator.

0049 adds nullable scope and expiry fields. Existing NULL expiry retains indefinite lifetime. Its restrictive policies need existing permissive access, the private principal helper and storage.objects policy authority. 0050 gates MAINTAIN on PostgreSQL 17 and checks effective table and sequence rights. Creator-specific schema defaults cannot cancel global PUBLIC execution. Rehearse under the intended migration identity first. On failure roll back the transaction. For post-commit recovery restore reviewed policy definitions, grants and creator ACLs from a pre-change snapshot in staging first. Preserve populated columns and prevent older code from silently ignoring expiry or scope. No production DDL ran.

## Phase 2 disposable PostgreSQL evidence

Run `python -m pytest tests/test_authz_assignment_index_postgres.py -k "control_relation_administration or dataset_control_table_migration" -q` with only the guarded loopback AUTHZ_TEST_DATABASE_URL. The fixture drops and recreates test schemas. Do not supply hosted connection settings.

| Relation | Historical pattern reproduced locally for both clients, effective TRUNCATE | After replay | After rollback |
|---|---|---|---|
| identity_bindings | yes | no | yes |
| organization_members | yes | no | yes |
| member_roles | yes | no | yes |
| organizational_assignments | yes | no | yes |
| dataset_authorization | yes | no | yes |
| resource_grants | yes | no | yes |
| working_copy_authorization | yes | no | yes |
| working_copy_assignments | yes | no | yes |
| manager_dataset_upload_grants | no | no | no |
| dataset_change_proposals | yes | no | yes |

test_dataset_control_table_migration_removes_only_client_truncate checks repeated execution, reversal and preserved service access. On a clean migrated fixture test_control_relation_administration_denied requires RLS enabled and SQLSTATE 42501 from anon and authenticated on each relation for INSERT, UPDATE, DELETE, TRUNCATE and ALTER TABLE. DML uses zero-row statements to isolate command privileges. This does not model provider default DML grants or prove row filtering under broader grants. No change to either ledger or the historical conclusion. The pre-existing recovery SQL already covers the targeted privilege. Additional production changes require separate approval.

## Phase 3 forward recovery and provider handoff

No new hosted session was available. The nine-target finding above is the last hosted snapshot. Effective table privileges are distinct from API reachability. Direct database access under those roles carries the recorded permission. Indirect routine invocation remains unverified. No historical receipt was recovered.

1. The owner should select the intended project in Supabase SQL Editor and run tools/verify_0046_and_defaults.sql in a read-only transaction. Preserve both ledger extracts and the ACL output. Review each executable definer routine with the owner, including its schema accessibility, caller checks, search path and dependencies. The disposable query listed four routines. Only private.insightflow_principal_id had authenticated EXECUTE, and none had anon EXECUTE. This is not a hosted finding.
2. Confirm ten public RLS tables owned by postgres, take a grantor-specific ACL snapshot, check inherited rights and arrange a maintenance window. Rehearse on an isolated copy without production records. tools/reconcile_0046_forward.sql is outside automatic migration discovery. It validates relation type, owner and RLS, revokes only client and PUBLIC TRUNCATE and aborts on residual effective rights. It never writes either ledger.
3. After separate approval only, BEGIN, execute the recovery file and repeat the read-only verification. Require ten present targets, zero effective client TRUNCATE, unchanged service access and expected owners. ROLLBACK on any discrepancy. Commit only after review. After commit a reversal requires a separately reviewed restoration from the original ACL snapshot. Never grant blanket privileges. Request provider intervention for inherited or provider-controlled defaults.
4. Both original and recovery SQL passed test_dataset_control_table_migration_removes_only_client_truncate including repeat and rollback on disposable PostgreSQL. Hosted staging remains blocked on the prerequisites above. Do not reuse production secrets or invoke the reset fixture there.
