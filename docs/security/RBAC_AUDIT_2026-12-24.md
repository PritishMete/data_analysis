# InsightFlow RBAC audit and remediation

Audit date: 2026-12-24  
Base: `main` at `f106b92c68397f89ce88541f9a6ddfd0903292a8`  
Working branch: `codex/rbac-security-audit-2026-12-24`

## Scope and architecture

The audit follows the existing Supabase identity binding, `organization_members`,
`member_roles`, `organizational_assignments`, `role_permissions`,
`resource_grants`, `dataset_authorization`, `working_copy_authorization`,
and server-provided `ui_policy`. It does not add a second RBAC authority.

Flutter web and native clients use the same server-provided management policy.
Navigation visibility is not treated as authorization. FastAPI resolves current
membership and assignments on protected requests. Unknown API routes are
protected by default; the `/v1/authz` route group performs its own token and
authorization checks.

## Confirmed findings

| Severity | Finding | Affected area | Remediation |
|---|---|---|---|
| High | Direct Supabase dataset RLS policies checked identity and a resource grant but did not check active membership, organization/workspace status, or branch assignment. A suspended member with a still-valid JWT and stale grant could retain direct Data API reads. | `datasets`, `dataset_versions`, `dataset_columns`, `dataset_rows` | Migration 0049 replaces the four read policies with one private security-definer predicate that checks current identity, active membership, active organization/workspace, role, branch, and explicit External Viewer share. |
| High | Invitation creation trusted raw `member_roles` rows for Organization Owner/Branch Head authority, rather than requiring a current active organizational assignment. A stale elevated role row could retain invitation authority. | `firebase_authz/supabase_provider.py::create_invitation` | Invitation authority now comes from the active server-resolved role set; branch checks also join active role assignment, membership, and location. |
| High | Working-copy authorization is resource-level only. `get_working_copy_rows` and analysis materialization read every row from the pinned source version after checking that the user has an active assignment to the working copy; there is no employee/section row filter. An employee or Team Lead can therefore see records outside their employee/team scope when a branch-wide dataset is copied. | `dataset_storage/service.py::get_working_copy_rows`, `load_managed_dataset_dataframe`, `working_copy_authorization` | Not safely fixable without a source-data classification/row-key contract. Recorded as a release blocker; do not treat this audit as complete until an explicit row-scope mapping and filtered read path are implemented and tested. |
| High | Management domain actor resolution checked identity and membership but not active organization/workspace status. | `firebase_authz/management_domain.py::_actor` | Actor lookup now joins active workspace and organization records and fails closed on any inactive layer. |
| Medium | Branch Head's live persisted role had `policies.manage`, although the source role contract excludes it and the Management Cell does not expose organization policy administration to Branch Heads. | `role_permissions`, `DEFAULT_ROLES` | Migration 0049 removes the persisted capability. Branch Head retains branch-scoped membership/user administration and approvals. |
| Medium | Supabase default table privileges granted `TRUNCATE` to `anon` and `authenticated`; migration 0046 revoked it from only a subset of current tables. | PostgreSQL grants/default privileges | Migration 0049 revokes TRUNCATE across current `public` tables and future tables created by the `postgres` migration role. |
| Medium | Legacy database role `analyst` existed but was absent from the application role-level/default-role map and managed dataset catalog allow-list. | `firebase_authz/schema.py`, dataset catalog | The existing role name is retained and mapped to its observed limited capability set. Catalog results are filtered through the role's explicit copy authorization. |
| Medium | External Viewer was absent from the managed dataset catalog role allow-list, despite backend support for explicit read-only dataset grants. | `firebase_authz/supabase_provider.py::list_dataset_catalog` | External Viewer catalog requests now use `dataset.view_original` and return only resources authorized by a current explicit grant. |
| Medium | Delegations had no revocation endpoint, and Organization Owner delegation creation did not bind the Team Lead, members, and datasets to the Team Lead's branch/sections. | `set_delegation`, `/v1/authz/delegations` | Creation validates Team Lead branch/sections, member section assignments, and dataset branch. Delegation use revalidates active delegated members. A scope-checked immediate revocation endpoint is added. |
| Medium | Provider management helpers conflated workspace and organization identifiers in several role/membership lookups. Live identifiers currently match, but the helper path was not safe if they diverged. | Supabase principal and assignment resolution | Actor resolution now uses existing `authorization_context`; target lookup checks the selected workspace and active organization; role lookups use the explicit organization/workspace pair. |

## Effective role and scope matrix

This matrix describes effective backend behavior, not merely the raw permission
bitset. Active organizational assignments and resource checks always narrow
the role.

| Role | Organization / branch / team scope | Employee visibility | Dataset access | User / approval authority | Reporting / admin / delegation |
|---|---|---|---|---|---|
| `organization_owner` | Organization-wide | Organization-wide management views | Original datasets read-only; working-copy mutation and original deletion are denied by service policy | Organization-wide membership and role assignment; employee approval; appoint Branch Heads and Managers; manage role definitions | Organization-wide reporting/audit and organization administration; delegation only within recipient Team Lead branch/team scope |
| `branch_head` | Exactly one active assigned branch | All employees and assignments in that branch | Original read/upload/delete/share/ACL within branch; working-copy administration within branch | Branch-scoped membership/role changes and employee approval; Team Lead approval | Branch reports/audit and structure; no organization-wide role-definition or policy administration; branch-only delegation |
| `manager` | Assigned branch, with team context | Employees/assignments in assigned branch; target writes remain branch checked | Original read within branch; upload/replacement only with active Manager upload grant; working copies and proposals within scope | No membership suspension/removal, role assignment, or organization-wide user administration; can request Team Lead assignment | Branch/team reporting; can create sections and request Team Lead approval; no delegation |
| `team_lead` | Active assigned section(s) in one branch | Assigned section only | No direct original read; working-copy creation only through explicit active delegation or copy grant | No membership or approval administration | Section reporting; no organization administration or nested delegation |
| `employee` | Own active assignment and explicit working-copy assignments | Self and assigned resources only | Explicitly assigned working copies; no protected original access | None | Own reporting/workspace actions only; no delegation |
| `analyst` | Employee-level assignment | Self and assigned resources only | No original access; copy access only where existing resource-grant/service path authorizes it | None | Analysis and worksheet capabilities only; no management/delegation |
| `data_analyst` | Employee-level assignment | Self and assigned resources only | Explicitly assigned working copies; no original access | None | Analysis and worksheet capabilities only; no management/delegation |
| `senior_data_analyst` | Employee-level assignment | Self and assigned resources only | Explicitly assigned working copies; no original access | None | Analysis and worksheet capabilities only; no management/delegation |
| `business_analyst` | Employee-level assignment | Self and assigned resources only | Explicitly assigned working copies; no original access | None | Analysis and worksheet capabilities only; no management/delegation |
| `data_scientist` | Employee-level assignment | Self and assigned resources only | Explicitly assigned working copies; no original access | None | Analysis and worksheet capabilities only; no management/delegation |
| `data_engineer` | Employee-level assignment | Self and assigned resources only | Explicitly assigned working copies; no original access | None | Analysis and worksheet capabilities only; no management/delegation |
| `ml_engineer` | Employee-level assignment | Self and assigned resources only | Explicitly assigned working copies; no original access | None | Analysis and worksheet capabilities only; no management/delegation |
| `analytics_engineer` | Employee-level assignment | Self and assigned resources only | Explicitly assigned working copies; no original access | None | Analysis and worksheet capabilities only; no management/delegation |
| `bi_developer` | Employee-level assignment | Self and assigned resources only | Explicitly assigned working copies; no original access | None | Analysis and worksheet capabilities only; no management/delegation |
| `data_architect` | Employee-level assignment | Self and assigned resources only | Explicitly assigned working copies; no original access | None | Analysis and worksheet capabilities only; no management/delegation |
| `data_quality_analyst` | Employee-level assignment | Self and assigned resources only | Explicitly assigned working copies; no original access | None | Analysis and worksheet capabilities only; no management/delegation |
| `data_governance_analyst` | Employee-level assignment | Self and assigned resources only | Explicitly assigned working copies; no original access | None | Analysis and worksheet capabilities only; no management/delegation |
| `external_viewer` | Explicitly shared resources in the member's organization; never implied organization-wide access | No employee-management visibility | Read-only original access only with a current explicit `dataset.view_original` grant | None | No reporting administration, user management, or delegation |

Legacy database role IDs `owner` and `viewer` are retained for compatibility.
New API role changes map those inputs to `organization_owner` and
`external_viewer` respectively.

## Live role inventory observations

Aggregate assignment counts were inspected without reading member identifiers or
changing records:

- `branch_head`, `manager`, `team_lead`, and `data_analyst` each had one active assignment in the inspected snapshot.
- `organization_owner` and `external_viewer` had no active assignments in that snapshot. The role definitions exist, but the designated Owner and any External Viewer onboarding should be verified before production rollout.
- `analyst` exists in the database but had no active assignment.
- `employee` is present in the source-level default role map but absent from the persisted database role catalog. It was not seeded because that would create a new persisted role. Employee access remains governed by the existing employee-level assignment/copy flows.
- Legacy `owner` and `viewer` role rows exist but had no active assignments.

## Manager `users.manage` review

The live Manager permission set does not include `users.manage` or
`membership.manage`. Migration 0036 already removed the historical Manager
membership-management capability. Supabase management services independently
deny Manager membership suspension/removal and role changes. Managers retain
employee visibility and scoped section/team workflows without organization
user administration.

## RLS, storage, and database access

The new private predicate is called only by authenticated SELECT policies. It
uses `auth.uid()`, active identity binding, active organization membership,
active organization/workspace, active role assignment, branch scope, and an
explicit grant for External Viewers. The old identity-only
`private.insightflow_principal_id()` helper is no longer used by client-facing
policies and its authenticated execution grant is revoked.

The live storage policies for the `managed-datasets` bucket explicitly deny
direct authenticated read, write, update, and delete. The audit found no
public views or materialized views. Remaining security-definer functions are
internal Supabase/trigger functions; application cleanup functions are not
executable by `anon` or `authenticated`.

Working-copy physical tables without client policies remain deny-by-default.
The inspected public schema has RLS enabled across the audited tables; tables
without policies remain inaccessible through authenticated direct reads.
The `anon` and `authenticated` database roles do not have BYPASSRLS.
`service_role` and the database owner do bypass RLS, so server code must
continue to authorize before every privileged database operation. The
service-role key was not present in the inspected Flutter authentication,
HTTP, configuration, or management files.

`TRUNCATE` is not governed by RLS, so it is explicitly revoked from
`PUBLIC`, `anon`, and `authenticated` for existing public API tables and
future public tables created by the `postgres` migration role.

## Flutter authorization behavior

The Flutter web and native applications share the same management shell.
Navigation is driven by backend `ui_policy`. The management shell signs out
on 401 and clears the cached management overview on 403. A failed protected
request therefore cannot keep a previously loaded management screen as an
authorization source. No visual redesign or unrelated UI changes are included.

## Remaining limitations requiring resolution before declaring the audit complete

1. **High severity, release blocker:** `dataset_authorization` is branch-scoped
   (`location_id`) and has no section-level dataset classification or generic
   row-to-employee mapping. Working-copy assignment is checked, but
   `get_working_copy_rows` and `load_managed_dataset_dataframe` return all rows
   from the pinned source version. Delegation validates Team Lead
   branch/section and active members, but it does not filter source rows.
   A separate reviewed data-classification/row-filter contract is required
   before employees or Team Leads can be guaranteed employee/section-filtered
   access to arbitrary branch datasets.
2. External Viewer shares are revocable by deleting the existing resource grant,
   but the current `resource_grants` schema has no expiration column. Expiring
   shares cannot be enforced without a backward-compatible schema/API addition.
3. `dataset_authorization` is organization/branch scoped rather than
   workspace-specific. The inspected production workspace and organization IDs
   currently match; a future multi-workspace-per-organization model needs an
   explicit dataset workspace key before enforcing a separate workspace
   boundary at the direct Supabase Data API layer.
4. The `supabase_admin` role has a public-schema default ACL that grants broad
   table privileges. The `postgres` migration role is not a member of
   `supabase_admin`, so it cannot change that role's default ACL. Current
   application tables are owned by `postgres` and are covered by migration
   0049; an owner-level administrative action is needed before allowing
   application tables to be created as `supabase_admin`.
5. No production migration has been applied. Migration 0049 must be reviewed
   and explicitly approved before production execution.

## Verification status

Tests are added for RLS role/scope enforcement, suspension during an active
session, revoked identity, inactive organization/workspace, TRUNCATE grants,
management actor lifecycle, catalog filtering, invitation authority, delegation
scope, and delegation revocation. CI results are intentionally not recorded
until the branch has been pushed and the corresponding GitHub Actions runs
have completed.
