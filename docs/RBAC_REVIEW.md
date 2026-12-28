# Management authorization review

Port of ca7e011c onto 557bab75. This is a source and local test review of the Supabase management flow. It is not a production policy inventory or release sign-off.

## Findings before changes

| Priority | Control and affected path | Evidence and disposition |
|---|---|---|
| High | GET /v1/authz/management, supabase_provider.management_snapshot | Branch Head delegation listing used organization scope. Bind operational lists to current assignments and active sources. |
| High | POST /v1/authz/delegations, authorize_dataset, create_working_copy | Migration 0007 records the recipient and expiry but no issuer assignment or section. Both reads checked status and time without proving continuing issuer authority. Bind to active assignments and recheck at use. |
| High | authorization_context and management_domain._permissions | Section validation differs between resolvers. Align section, branch and role checks and exclude stale administrative permissions. |
| Medium | management_shell.dart request, management_domain._management_ui_policy_for_permissions | Write denials did not invalidate management details. Read-only viewer policy should stay read-only even with stale permission rows. |
| Existing safeguards | membership/status, set_approved_employee, working copy detail | Active Owner or Branch Head checks and branch predicates already exist. Migration 0036 removes broad Manager capabilities. Preserve section creation and lead requests. |
| Existing safeguards | external_viewer original read | Requires an explicit resource_grants row, active dataset and current membership. Migration 0003 has no expiry column. |

## Role matrix

Each row is limited to the selected organization and active workspace membership. Branch means the active assigned location. Section means a team within that branch. Reporting describes management audit or authorized analytics. Copy and upload operations remain subject to their individual grants and resource checks.

| Role | Branch / team and employee visibility | Data | People and approvals | Reporting | Administration and delegation |
|---|---|---|---|---|---|
| organization_owner | All branches, sections and people in organization | Read-only oversight | Membership, managers and leads | Organization audit | Structure and roles, no operational copy issuance |
| branch_head | One branch, its sections and people | Manage branch originals and copies | Lower ranks, approvals, invitations | Branch audit | Branch structure and authorized copy delegation |
| manager | Assigned branch / team | Branch reads, proposals, granted uploads | Section creation and lead requests, no membership administration | Permitted analytics | No organization administration or direct copy delegation |
| team_lead | Assigned section and people | Authorized copies and requests | No membership approval | Permitted analytics | Can receive scoped copy delegation |
| data_analyst | Assigned scope, self | Authorized copies | None | Permitted analytics | None |
| senior_data_analyst | Assigned scope, self | Authorized copies | None | Permitted analytics | None |
| business_analyst | Assigned scope, self | Authorized copies | None | Permitted analytics | None |
| data_scientist | Assigned scope, self | Authorized copies | None | Permitted analytics | None |
| data_engineer | Assigned scope, self | Authorized copies | None | Permitted analytics | None |
| ml_engineer | Assigned scope, self | Authorized copies | None | Permitted analytics | None |
| analytics_engineer | Assigned scope, self | Authorized copies | None | Permitted analytics | None |
| bi_developer | Assigned scope, self | Authorized copies | None | Permitted analytics | None |
| data_architect | Assigned scope, self | Authorized copies | None | Permitted analytics | None |
| data_quality_analyst | Assigned scope, self | Authorized copies | None | Permitted analytics | None |
| data_governance_analyst | Assigned scope, self | Authorized copies | None | Permitted analytics | None |
| employee | Assigned scope, self | Authorized copies | None | Permitted analytics | None |
| external_viewer | Assigned workspace, self | Explicit shared originals, read only | None | Shared reads only | None |

Migration 0031 retired generic employee in PostgreSQL and mapped existing assignments to data_analyst. The legacy schema retains employee and aliases owner and viewer. The matrix describes the intended upper bounds for these workflows. It does not confer permissions. The server supplies ui_policy.

## Review and rollout constraints

Migration 0049 is additive for existing writers and requires the existing Supabase roles and storage schema. Apply it before any backend version that queries the new columns. It does not update production rows. It restricts client privileges on delegations, adds a restrictive resource-grant read policy, and keeps managed archives backend-only alongside unrelated permissive bucket policies.

Existing grants retain their previous lifetime until replaced. POST /v1/authz/resource-grants accepts an optional expires_at in Unix milliseconds for external original reads. Empty permissions revoke the read. POST /v1/authz/delegations accepts an optional section_id to disambiguate multiple team assignments. Older delegations with unknown origin cannot authorize new copies. A current Branch Head must reissue them after review. No automatic backfill or deletion is proposed.

The current Supabase decision is checked on requests. This change does not revoke Supabase refresh tokens globally or erase data already delivered. The management shell drops its data on denial and rechecks on resume. There is no push invalidation while idle.

## Verification boundaries

The local PostgreSQL tests use the existing disposable migration fixture. API tests replace only token verification with test identities. They exercise distinct workspace and organization IDs, scoped management actions, disabled membership, expiration, unsharing, delegation and revocation. Storage isolation is tested with a second permissive SELECT policy. These checks do not certify deployed grants, direct customer database access, or provider-managed configuration.

Further review is required for other FastAPI route families, exports, batch operations, legacy Firebase paths, platform administration, downstream copy controls, views and RPCs, client caches outside Management Cell, and signed-in native and browser sessions. Production release is blocked pending review and complete verification.

## Additional verification for PR 412

At da3c89ff3cf13f5baa77c8d087110e70e4ad2fc0, test_directory_http_role_transitions_and_scope uses a fixture identity with real PostgreSQL membership and assignment resolution. It checks the exact locations, sections and assignments returned to an owner, head, manager and team lead, foreign workspace denial, section reassignment and loss of membership. The stale manager role remains in the fixture across changes. test_revocation_and_membership_rollback_on_audit_failure forces a database error during auditing and checks transaction rollback for invitation and membership changes. Both are in tests/test_authz_assignment_index_postgres.py.

The separate real Auth exercise is recorded in [reconciliation](AUTHORIZATION_RECONCILIATION.md). The [HTTP inventory](HTTP_AUTHORIZATION_INVENTORY.md) distinguishes middleware tests from domain outcomes. See [release status](RBAC_RELEASE_STATUS.md) for limits.

## Handler evidence after reconciling main

At f54ec6a592c5e515e09b17e4f8ee97f13b45e773 test_directory_http_role_transitions_and_scope checks the following in disposable PostgreSQL. The verified identity is a fixture. Each request resolves current permissions against the database.

| Role | Directory and audit | Create branch | Update branch |
|---|---|---|---|
| organization_owner | Both branches in organization, both audit events | Allowed | Both branches |
| branch_head | Assigned branch and its audit event | Denied | Assigned branch only |
| manager | Assigned branch, audit denied | Denied | Denied |
| team_lead | Assigned section, audit denied | Denied | Denied |
| data_analyst | No new directory assertion | Denied | Denied |
| external_viewer | No new directory assertion | Denied | Denied |

POST locations produced one success, one anonymous rejection and 12 forbidden responses. PATCH locations produced three successes, one anonymous rejection and 22 forbidden responses. Each write checked branch names by ID and audit counts. Foreign workspace and foreign target cases were denied. The read fixture retains the stale manager row. The write fixture synchronizes the member role with each active assignment. The initial write fixture left the manager row unchanged and correctly lacked the permission for the positive branch head case. No runtime policy was changed.

The original employee role remains retired under migration 0031. Other professional roles, storage integration and generalization to all other endpoints remain unverified by these tests.

## PR 412 follow-up against 9e773945

The platform support grant in insightflow_company_admins is independent of tenant roles. Assigning it in a disposable fixture tests a separate, existing authorization path. It is never inferred from management permissions or Flutter visibility.

| Evidence | Allowed control | Denied control and effects |
|---|---|---|
| test_diagnostic_owner_http_scope_and_export | Organization owner sees tenant events, user directory, timeline, search, audit and JSON/CSV exports | Anonymous 401, manager 403 and absent organization membership 409. Denied reads preserve diagnostic events and audit rows. |
| Same PostgreSQL test, company routes | Explicit active company administrator sees both fixture organizations and records one audit per call | Tenant owner, ordinary manager and revoked company grant 403. Anonymous 401. Platform audit and tenant records remain unchanged. |
| test_session.manager_upload_lifecycle | Owner issues and withdraws a manager grant. Manager location and personal grant lists change immediately. | Manager cannot issue or revoke. Denials preserve grants, proposals and audit count. No file upload is implied. |
| test_cancel_http_requires_matching_claim_and_preserves_other_transactions | Matching transaction capability changes only its pending transaction | Mismatched capability gets the same 204 and leaves both records unchanged. A later claim on a cancelled record fails. |

The diagnostic handler test uses an identity fixture with real PostgreSQL policy resolution. The test caught a PostgreSQL parameter typing error when no branch filter was selected. The six affected queries now cast the optional filter to text for the NULL check. The predicates, tenant checks and role requirements remain unchanged. Positive organization-wide cases and denied requests run against the same handlers.

## Publication and copy evidence at 65198cd27c58af58fdb4456fe89f11a4e7e2fefa

Run `python tools/local_session_check.py` for test_session and verify_publication. The local Auth run completed with cleanup. The assigned branch head published two versions. A granted manager submitted two proposals. The head rejected one and approved the next. Both the manager and same-organization owner received 403 on both decisions. These are observed workflow restrictions requiring policy review. Retained rejected rows now reserve their version numbers. Concurrent writers remain untested.

The head read the approved value through both copy endpoints. Anonymous and unshared external viewer reads were denied. Denials compare membership, assignments, grants, copies, proposals, audit events, registry, physical rows and local CSV bytes. Injected failure before archive removal preserved the snapshot. Retry cleared the archive and marked the dataset deleted. Real PostgreSQL and Supabase Auth ran locally. The temporary filesystem substituted for the Storage SDK transport. Partial multi-object failure, hosted Storage policies and cross-tenant copy transfers still need independent evidence.

## Phase 2 self-service routes

test_session / self_reads uses a branch head and a second existing workspace in org-z. In each of active, suspended and removed states the same session sees its own current status on GET /v1/authz/me and /v1/authz/membership. Both routes reject anonymous access. The foreign membership request returns 403. The foreign identity request returns an empty authorization context with 200. Own suspended and removed contexts carry no workspace authorization or permissions. Successful status disclosure does not authorize workspace operations. No changes to role hierarchy or ui_policy.
