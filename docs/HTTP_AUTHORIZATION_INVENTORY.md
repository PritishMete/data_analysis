# HTTP authorization review inventory

183 distinct method and route templates from the local FastAPI app, including nested routers. Static assets are excluded. This inventory describes review expectations, not a certification of runtime behavior. Action names come from middleware and workflow contracts. Descriptive labels indicate a domain decision rather than a new permission. Roles identify candidate callers subject to active grants and scope. Owner means organization_owner and head means branch_head. Scope always stays within the active organization unless explicitly platform-level, public or personal. Middleware fallback and special route handlers must both be checked in the deployed configuration.

Counts are observations from the local combined pytest run, grouped by method and template. They can include isolated routers and mocks. A dash means no response observed at APIRoute.handle. Early middleware rejection and direct service tests are not counted. Only named assertions were manually associated with this review. Missing scenarios list test work, not findings. For every protected row also verify authenticated success, anonymous denial, removed membership, and every ineligible role. The separate Docker session test is excluded from counts.

### How to reproduce

Use disposable databases as described in the backend test instructions. Run python -m pytest -p tools.observe_http_tests tests -q -rs serially. The local http-observations.json contains only method, template, status and frequency. This run observed responses for 56 of the 183 entries. Keep response observations separate from permission assertions.

- tests/test_http_authorization_inventory.py checks registration equality and one anonymous dispatch per entry. A named gate requires 401 before downstream execution. For 88 handler decisions and five public entries the test asserts middleware handoff only. A handler label alone makes no claim about downstream authentication.
- For every named dispatch gate (90 rows), python tools/local_session_check.py exercised real local Auth and PostgreSQL. An active branch head with the fixture grants reached an inert handler (204). A foreign workspace and rotated tokens after suspension or removal each received 403. The handler never performs the requested operation. These are middleware assertions only.
- Directory evidence is test_directory_http_role_transitions_and_scope. Docker evidence comes from tools/local_session_case.py. Rollback refers to test_revocation_and_membership_rollback_on_audit_failure. See [release limits](RBAC_RELEASE_STATUS.md) for untested effects.

## ai_routes

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| GET | `/aliases` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| GET | `/memory` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| GET | `/v1/system/diagnostics` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| POST | `/add_training` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/alias` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/log_result` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/parse_command` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/retrain` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |

## dataset_storage.routes

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| DELETE | `/v1/managed-datasets/upload-grants/{grant_id}` | Supabase | dataset.upload_grants.manage | workspace / branch / dataset or grant | head | destructive / mixed | — | unverified | foreign resource, scope change and grant withdrawal, confirmation and transaction rollback | handler |
| DELETE | `/v1/managed-datasets/{dataset_id}` | Supabase | dataset.delete | workspace / branch / dataset or grant | authorized head | destructive / mixed | — | unverified | role matrix, copy dependencies, storage failure, confirmation and transaction rollback | dataset.delete + resource |
| GET | `/v1/managed-datasets` | Supabase | catalog visibility | workspace / branch / dataset or grant | eligible member | read / check | 200 × 1 | unverified | foreign resource, scope change and grant withdrawal | handler |
| GET | `/v1/managed-datasets/proposals` | Supabase | proposal visibility | workspace / branch / dataset or grant | proposer/reviewer | read / check | — | unverified | foreign resource, scope change and grant withdrawal | handler |
| GET | `/v1/managed-datasets/upload-grants` | Supabase | dataset.upload_grants.manage | workspace / branch / dataset or grant | head | read / check | — | unverified | foreign resource, scope change and grant withdrawal | handler |
| GET | `/v1/managed-datasets/upload-grants/me` | Supabase | own grants | workspace / branch / dataset or grant | manager | read / check | — | unverified | foreign resource, scope change and grant withdrawal | handler |
| GET | `/v1/managed-datasets/upload-scope` | Supabase | upload scope | workspace / branch / dataset or grant | authorized uploader | read / check | — | unverified | foreign resource, scope change and grant withdrawal | handler |
| GET | `/v1/managed-datasets/working-copies/{working_copy_id}/profile` | Supabase | working_copy.view | workspace / branch / dataset or grant | assigned member | read / check | — | unverified | foreign resource, scope change and grant withdrawal | handler |
| GET | `/v1/managed-datasets/working-copies/{working_copy_id}/rows` | Supabase | working_copy.view | workspace / branch / dataset or grant | assigned member | read / check | — | unverified | foreign resource, scope change and grant withdrawal | handler |
| GET | `/v1/managed-datasets/{dataset_id}` | Supabase | dataset.view_original | workspace / branch / dataset or grant | authorized reader or explicit viewer | read / check | — | unverified | foreign resource, scope change and grant withdrawal | dataset.view_original + resource |
| GET | `/v1/managed-datasets/{dataset_id}/download` | Supabase | dataset.view_original | workspace / branch / dataset or grant | authorized reader or explicit viewer | read / check | — | unverified | foreign resource, scope change and grant withdrawal | dataset.view_original + resource |
| GET | `/v1/managed-datasets/{dataset_id}/profile` | Supabase | dataset.view_original | workspace / branch / dataset or grant | authorized reader or explicit viewer | read / check | — | unverified | foreign resource, scope change and grant withdrawal | dataset.view_original + resource |
| GET | `/v1/managed-datasets/{dataset_id}/rows` | Supabase | dataset.view_original | workspace / branch / dataset or grant | authorized reader or explicit viewer | read / check | — | unverified | foreign resource, scope change and grant withdrawal | dataset.view_original + resource |
| POST | `/v1/managed-datasets` | Supabase | original upload | workspace / branch / dataset or grant | head/granted manager | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | handler |
| POST | `/v1/managed-datasets/duplicate-check` | Supabase | upload scope | workspace / branch / dataset or grant | authorized uploader | read / check | — | unverified | foreign resource, scope change and grant withdrawal | handler |
| POST | `/v1/managed-datasets/oracle/uploads` | Supabase | upload scope | workspace / branch / dataset or grant | authorized uploader | write or compute | 401 × 1, 403 × 2 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | handler |
| POST | `/v1/managed-datasets/oracle/uploads/{upload_id}/complete` | Supabase | upload scope | workspace / branch / dataset or grant | authorized uploader | write or compute | 401 × 1 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | handler |
| POST | `/v1/managed-datasets/proposals` | Supabase | proposal submission | workspace / branch / dataset or grant | eligible manager | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | handler |
| POST | `/v1/managed-datasets/proposals/{proposal_id}/decision` | Supabase | dataset.proposal.review | workspace / branch / dataset or grant | head | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | handler |
| POST | `/v1/managed-datasets/upload-grants` | Supabase | dataset.upload_grants.manage | workspace / branch / dataset or grant | head | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | handler |
| POST | `/v1/managed-datasets/{dataset_id}/copy-controls` | Supabase | copy authorization | workspace / branch / dataset or grant | authorized grantor | destructive / mixed | 200 × 5, 401 × 12, 403 × 19 | unverified | foreign resource, scope change and grant withdrawal, confirmation and transaction rollback | handler |
| POST | `/v1/managed-datasets/{dataset_id}/proposals` | Supabase | proposal submission | workspace / branch / dataset or grant | eligible manager | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | handler |
| POST | `/v1/managed-datasets/{dataset_id}/versions` | Supabase | version update authority | workspace / branch / dataset or grant | head/granted manager | destructive / mixed | — | unverified | foreign resource, scope change and grant withdrawal, confirmation and transaction rollback | handler |
| POST | `/v1/managed-datasets/{dataset_id}/working-copies` | Supabase | dataset.create_working_copy | workspace / branch / dataset or grant | copy grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | dataset.create_working_copy + resource |

## excel_auth_handoff.routes

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| POST | `/v1/excel-auth/handoff/cancel` | handoff proof | cancellation | bound transaction | initiator | destructive / mixed | — | unverified | expiry, session ownership, reuse, confirmation and transaction rollback | handler |
| POST | `/v1/excel-auth/handoff/claim` | claim secret | single redemption | bound transaction | initiator | write or compute | 200 × 1, 202 × 1, 404 × 1 | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/excel-auth/handoff/complete` | Supabase | identity confirmation | bound transaction | signed-in subject | write or compute | 204 × 3, 503 × 1 | unverified | identity binding and stale session, side-effect isolation | handler |
| POST | `/v1/excel-auth/handoff/create` | handoff initiation | new transaction | one client | initiator | write or compute | 201 × 1, 503 × 1 | unverified | expiry, session ownership, reuse, side-effect isolation | handler |

## firebase_authz.admin_diagnostics

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| GET | `/v1/admin/audit` | Supabase | admin allowlist | support / platform boundary | diagnostic or company admin | read / check | — | unverified | support scope, expired grant and audit | handler |
| GET | `/v1/admin/export` | Supabase | admin allowlist | support / platform boundary | diagnostic or company admin | read / check | — | unverified | support scope, expired grant and audit | handler |
| GET | `/v1/admin/overview` | Supabase | admin allowlist | support / platform boundary | diagnostic or company admin | read / check | — | unverified | support scope, expired grant and audit | handler |
| GET | `/v1/admin/support/search` | Supabase | admin allowlist | support / platform boundary | diagnostic or company admin | read / check | — | unverified | support scope, expired grant and audit | handler |
| GET | `/v1/admin/users` | Supabase | admin allowlist | support / platform boundary | diagnostic or company admin | read / check | — | unverified | support scope, expired grant and audit | handler |
| GET | `/v1/admin/users/{principal_id}/timeline` | Supabase | admin allowlist | support / platform boundary | diagnostic or company admin | read / check | — | unverified | support scope, expired grant and audit | handler |
| POST | `/v1/admin/events` | Supabase | own diagnostic session | subject | reporter | write or compute | — | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/diagnostics/events` | diagnostic protocol | session validation | diagnostic session | reporter | write or compute | 200 × 2, 403 × 1, 422 × 1 | unverified | expiry, session ownership, reuse, side-effect isolation | handler |
| POST | `/v1/diagnostics/sessions` | diagnostic protocol | session validation | diagnostic session | reporter | write or compute | 200 × 2 | unverified | expiry, session ownership, reuse, side-effect isolation | handler |
| POST | `/v1/diagnostics/sessions/claim` | Supabase | own diagnostic session | subject | reporter | write or compute | 200 × 2, 403 × 2 | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |

## firebase_authz.captcha

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| POST | `/captcha/google` | Supabase | analysis.run / CAPTCHA flow | workspace + resource | sign-in subject | read / check | 204 × 5, 403 × 24, 422 × 8, 503 × 5 | unverified | identity binding and stale session | analysis.run + resource |

## firebase_authz.company_admin_diagnostics

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| GET | `/v1/company-admin/audit` | Supabase | admin allowlist | support / platform boundary | diagnostic or company admin | read / check | — | unverified | support scope, expired grant and audit | handler |
| GET | `/v1/company-admin/backend-requests` | Supabase | admin allowlist | support / platform boundary | diagnostic or company admin | read / check | — | unverified | support scope, expired grant and audit | handler |
| GET | `/v1/company-admin/companies` | Supabase | admin allowlist | support / platform boundary | diagnostic or company admin | read / check | — | unverified | support scope, expired grant and audit | handler |
| GET | `/v1/company-admin/events/search` | Supabase | admin allowlist | support / platform boundary | diagnostic or company admin | read / check | — | unverified | support scope, expired grant and audit | handler |
| GET | `/v1/company-admin/overview` | Supabase | admin allowlist | support / platform boundary | diagnostic or company admin | read / check | — | unverified | support scope, expired grant and audit | handler |
| GET | `/v1/company-admin/users` | Supabase | admin allowlist | support / platform boundary | diagnostic or company admin | read / check | — | unverified | support scope, expired grant and audit | handler |
| GET | `/v1/company-admin/users/{principal_id}/timeline` | Supabase | admin allowlist | support / platform boundary | diagnostic or company admin | read / check | — | unverified | support scope, expired grant and audit | handler |

## firebase_authz.email_unsubscribe

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| GET | `/email/unsubscribe` | Supabase | analysis.run / recipient link | workspace + resource | recipient | read / check | 200 × 1, 400 × 1 | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| POST | `/email/unsubscribe` | Supabase | analysis.run / recipient link | workspace + resource | recipient | write or compute | 200 × 4, 400 × 3 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |

## firebase_authz.management_routes

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| GET | `/v1/authz/management/assignments` | Supabase | assignment visibility | org / branch / section / target | scoped management | read / check | 200 × 4, 401 × 1, 403 × 7 | directory test: exact sets for four roles, foreign workspace, anonymous and disabled member | additional role and multiple assignment combinations | handler |
| GET | `/v1/authz/management/assignments/team-lead/requests` | Supabase | request visibility | org / branch / section / target | head/manager | read / check | — | unverified | foreign organization and branch, reassignment | handler |
| GET | `/v1/authz/management/assignments/{assignment_id}/profile` | Supabase | profile visibility | org / branch / section / target | scoped management | read / check | — | unverified | foreign organization and branch, reassignment | handler |
| GET | `/v1/authz/management/audit` | Supabase | audit.view | org / branch / section / target | owner/head | read / check | — | unverified | foreign organization and branch, reassignment | handler |
| GET | `/v1/authz/management/data-access/catalog` | Supabase | dataset visibility | org / branch / section / target | authorized member | read / check | — | unverified | foreign organization and branch, reassignment | handler |
| GET | `/v1/authz/management/data-access/requests` | Supabase | copy request visibility | org / branch / section / target | requester/reviewer | read / check | — | unverified | foreign organization and branch, reassignment | handler |
| GET | `/v1/authz/management/locations` | Supabase | location visibility | org / branch / section / target | scoped management | read / check | 200 × 4, 401 × 1, 403 × 7 | directory test: exact sets for four roles, foreign workspace, anonymous and disabled member | additional role and multiple assignment combinations | handler |
| GET | `/v1/authz/management/overview` | Supabase | organization.view | org / branch / section / target | scoped management | read / check | — | unverified | foreign organization and branch, reassignment | handler |
| GET | `/v1/authz/management/people` | Supabase | membership visibility | org / branch / section / target | scoped management | read / check | — | unverified | foreign organization and branch, reassignment | handler |
| GET | `/v1/authz/management/sections` | Supabase | section visibility | org / branch / section / target | scoped management | read / check | 200 × 5, 401 × 1, 403 × 7 | directory test: exact sets for four roles, foreign workspace, anonymous and disabled member | additional role and multiple assignment combinations | handler |
| PATCH | `/v1/authz/management/locations/{location_id}` | Supabase | location.update | org / branch / section / target | owner/head | write or compute | — | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/authz/management/assignments/manager` | Supabase | manager.assign | org / branch / section / target | owner/head | write or compute | — | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/authz/management/assignments/manager/change` | Supabase | manager.replace | org / branch / section / target | owner/head | destructive / mixed | — | unverified | foreign organization and branch, reassignment, confirmation and transaction rollback | handler |
| POST | `/v1/authz/management/assignments/reporting` | Supabase | reporting authority | org / branch / section / target | scoped management | write or compute | — | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/authz/management/assignments/team-lead` | Supabase | team_lead.assign | org / branch / section / target | owner/head | write or compute | — | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/authz/management/assignments/team-lead/request` | Supabase | team_lead.request | org / branch / section / target | manager | write or compute | — | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/authz/management/assignments/team-lead/requests/{request_id}/decision` | Supabase | team_lead.approve | org / branch / section / target | head | write or compute | — | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/authz/management/data-access/requests` | Supabase | dataset.copy.request | org / branch / section / target | eligible member | write or compute | — | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/authz/management/data-access/requests/{request_id}/decision` | Supabase | dataset.copy.approve | org / branch / section / target | authorized reviewer | write or compute | — | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/authz/management/data-access/working-copies/assign` | Supabase | working_copy.assign | org / branch / section / target | authorized assigner | write or compute | — | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/authz/management/locations` | Supabase | organization.structure.manage | org / branch / section / target | owner | write or compute | — | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/authz/management/sections` | Supabase | organization.section.create | org / branch / section / target | owner/head/manager | write or compute | — | Docker head success, suspended and removed denial, unchanged section names and audit count | foreign organization and branch, reassignment, side-effect isolation | handler |

## firebase_authz.routes

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| GET | `/v1/authz/invitations/pending` | Supabase | self identity | self / onboarding context | subject | read / check | — | unverified | identity binding and stale session | handler |
| GET | `/v1/authz/management` | Supabase | organization.view | workspace + assignment | active eligible member | read / check | 200 × 1 | branch listing, Docker head active, suspended and removed with prior and rotated tokens | all roles, transferred branches, concurrent removal | handler |
| GET | `/v1/authz/me` | Supabase | self identity | self / onboarding context | subject | read / check | 200 × 2, 401 × 1 | unverified | identity binding and stale session | handler |
| GET | `/v1/authz/membership` | Supabase | self identity | self / onboarding context | subject | read / check | 200 × 1 | unverified | identity binding and stale session | handler |
| GET | `/v1/authz/profile/me` | Supabase | self identity | self / onboarding context | subject | read / check | — | unverified | identity binding and stale session | handler |
| GET | `/v1/authz/provider-diagnostics` | Supabase | provider identity | self / onboarding context | subject | read / check | 200 × 2 | unverified | identity binding and stale session | handler |
| POST | `/v1/authz/account/cleanup` | Supabase | account cleanup | own account | account subject | destructive / mixed | — | unverified | identity binding and stale session, confirmation and transaction rollback | handler |
| POST | `/v1/authz/approved-employees` | Supabase | approval authority | workspace + assignment | owner/head | write or compute | 403 × 2 | manager and foreign branch denial | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/authz/bootstrap-owner` | Supabase | bootstrap eligibility | self / onboarding context | eligible founder | write or compute | — | unverified | identity binding and stale session, side-effect isolation | handler |
| POST | `/v1/authz/check` | Supabase | requested action | workspace + optional resource | current grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | handler |
| POST | `/v1/authz/datasets/grants` | Supabase | dataset.manage_acl | workspace + assignment + resource | authorized grantor | destructive / mixed | — | unverified | foreign resource, scope change and grant withdrawal, confirmation and transaction rollback | handler |
| POST | `/v1/authz/datasets/register` | Supabase | dataset registration | workspace + assignment | authorized uploader | write or compute | 200 × 1 | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/authz/delegations` | Supabase | delegation.manage | workspace + assignment + resource | head | write or compute | 200 × 1, 403 × 2 | issuer, recipient, section and revocation | concurrent issuer changes, audit rollback, side-effect isolation | handler |
| POST | `/v1/authz/invitations` | Supabase | invitation.manage | workspace + assignment | owner/head | write or compute | — | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/authz/invitations/accept` | Supabase | bound invitation | self / onboarding context | invitee | write or compute | — | unverified | identity binding and stale session, side-effect isolation | handler |
| POST | `/v1/authz/invitations/password-setup-complete` | Supabase | bound invitation | self / onboarding context | invitee | write or compute | — | unverified | identity binding and stale session, side-effect isolation | handler |
| POST | `/v1/authz/invitations/resend` | Supabase | invitation.manage | workspace + assignment | owner/head | write or compute | — | unverified | foreign organization and branch, reassignment, side-effect isolation | handler |
| POST | `/v1/authz/invitations/revoke` | Supabase | invitation.manage | workspace + assignment | owner/head | destructive / mixed | 200 × 2, 401 × 1, 403 × 35 | anonymous, specialists, viewer, manager, lead, owner, foreign org, inactive session and audit, Docker session and service rollback on audit error | concurrent acceptance and revoke, confirmation | handler |
| POST | `/v1/authz/membership/status` | Supabase | active membership authority | workspace + assignment | owner/head | destructive / mixed | 200 × 1, 401 × 1, 403 × 2 | manager and cross-branch denial, head success + audit, Docker session and service rollback on audit error | last owner, concurrent status transitions, confirmation | handler |
| POST | `/v1/authz/organizations/register` | Supabase | registration eligibility | self / onboarding context | new founder | write or compute | 200 × 2, 401 × 1, 422 × 1 | unverified | identity binding and stale session, side-effect isolation | handler |
| POST | `/v1/authz/register-company` | Supabase | bootstrap eligibility | self / onboarding context | eligible founder | write or compute | — | unverified | identity binding and stale session, side-effect isolation | handler |
| POST | `/v1/authz/resource-grants` | Supabase | resource grant authority | workspace + assignment + resource | authorized grantor | destructive / mixed | 200 × 4 | grant, expire, remove, viewer read | cross-organization write, revoked grantor, confirmation and transaction rollback | handler |
| POST | `/v1/authz/roles` | Supabase | roles.manage | workspace + assignment | owner | destructive / mixed | — | unverified | foreign organization and branch, reassignment, confirmation and transaction rollback | handler |
| POST | `/v1/authz/roles/mutate` | Supabase | role administration | workspace + assignment | owner | destructive / mixed | — | unverified | foreign organization and branch, reassignment, confirmation and transaction rollback | handler |
| POST | `/v1/authz/working-copies` | Supabase | dataset.create_working_copy | workspace + assignment + resource | resource grantee | write or compute | 200 × 1 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | handler |
| PUT | `/v1/authz/profile/me` | Supabase | self profile edit | self / onboarding context | subject | write or compute | — | unverified | identity binding and stale session, side-effect isolation | handler |

## main

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| GET | `/` | public | none | public | all | read / check | — | unverified | public response contract | public |
| GET | `/currency/rates` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| GET | `/health` | public | none | public | all | read / check | 503 × 2 | unverified | public response contract | public |
| GET | `/ping` | public | none | public | all | read / check | 200 × 1 | unverified | public response contract | public |
| GET | `/powerbi/ping` | public | none | public | all | read / check | 200 × 1 | unverified | public response contract | public |
| GET | `/powerbi/reports/{filename}` | Supabase | data.view | workspace + resource | action grantee | read / check | 200 × 2 | unverified | foreign resource, scope change and grant withdrawal | data.view + resource |
| GET | `/powerbi/transform/list` | Supabase | analysis.run | workspace + resource | action grantee | read / check | 200 × 1 | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| GET | `/transform/history/{session_id}` | Supabase | history.view | workspace + resource | action grantee | read / check | 200 × 1 | unverified | foreign resource, scope change and grant withdrawal | history.view + resource |
| GET | `/transform/list` | Supabase | worksheet.modify | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | worksheet.modify + resource |
| GET | `/v1/build-info` | public | none | public | all | read / check | 200 × 1 | unverified | public response contract | public |
| POST | `/agentic_categorize` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/agentic_command` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | 200 × 3 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/agentic_filter_intent` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/agentic_filter_plan` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/agentic_sheet_name` | Supabase | worksheet.create | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | worksheet.create + resource |
| POST | `/analysis_business_context` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/analyze` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/analyze-report` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/analyze-report-focused` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/clean_data` | Supabase | worksheet.modify | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | worksheet.modify + resource |
| POST | `/location/enrich` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/powerbi/business-analysis` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | 200 × 10 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/powerbi/customer-clean` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | 200 × 1 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/powerbi/dashboard` | Supabase | worksheet.create | workspace + resource | action grantee | write or compute | 200 × 1 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | worksheet.create + resource |
| POST | `/powerbi/date-dimension` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | 200 × 1 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/powerbi/detail-analysis` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | 200 × 2 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/powerbi/order-clean` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | 200 × 1 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/powerbi/product-clean` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | 200 × 1 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/sentiment_analysis` | Supabase | analysis.run | workspace | action grantee | write or compute | — | unverified | foreign organization and branch, reassignment, side-effect isolation | analysis.run + workspace |
| POST | `/smart_query` | Supabase | analysis.run | workspace | action grantee | write or compute | 200 × 3 | unverified | foreign organization and branch, reassignment, side-effect isolation | analysis.run + workspace |
| POST | `/suggest_analysis_types` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/transform/apply` | Supabase | worksheet.modify | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | worksheet.modify + resource |
| POST | `/transform/preview` | Supabase | worksheet.modify | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | worksheet.modify + resource |
| POST | `/transform/range_binning` | Supabase | worksheet.modify | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | worksheet.modify + resource |
| POST | `/transform/redo` | Supabase | operation.undo.own | workspace + resource | action grantee | destructive / mixed | — | unverified | foreign resource, scope change and grant withdrawal, confirmation and transaction rollback | operation.undo.own + resource |
| POST | `/transform/undo` | Supabase | operation.undo.own | workspace + resource | action grantee | destructive / mixed | — | unverified | foreign resource, scope change and grant withdrawal, confirmation and transaction rollback | operation.undo.own + resource |
| POST | `/v1/chat/plan` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | 200 × 5, 400 × 1 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/v1/local-planner/command` | Supabase | analysis.run | workspace | action grantee | write or compute | 200 × 1, 400 × 2 | unverified | foreign organization and branch, reassignment, side-effect isolation | analysis.run + workspace |
| POST | `/v1/local-planner/filter` | Supabase | analysis.run | workspace | action grantee | write or compute | 200 × 1, 400 × 2 | unverified | foreign organization and branch, reassignment, side-effect isolation | analysis.run + workspace |
| POST | `/v2/detail-analysis` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | 200 × 3 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/v2/detail-analysis/path` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/v2/excel/context` | Supabase | data.view | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | data.view + resource |
| POST | `/v2/excel/scan` | Supabase | data.view | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | data.view + resource |

## memory_engine.routes

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| GET | `/v2/memory-engine/best-pipeline` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| GET | `/v2/memory-engine/best-sql` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| GET | `/v2/memory-engine/ranker-info` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| GET | `/v2/memory-engine/similar-query` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| GET | `/v2/memory-engine/training-export` | Supabase | analysis.run | workspace + resource | action grantee | read / check | 200 × 2, 400 × 1 | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| PATCH | `/v2/memory-engine/feedback/{query_history_id}` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |

## personal_expenses

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| POST | `/v1/authz/personal-expenses` | Supabase | expense verification | own ledger | verified subject | destructive / mixed | — | unverified | identity binding and stale session, confirmation and transaction rollback | handler |

## plan_cache.routes

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| GET | `/v2/plan-cache/lookup` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| POST | `/v2/plan-cache/invalidate/query` | Supabase | analysis.run | workspace + resource | action grantee | destructive / mixed | — | unverified | foreign resource, scope change and grant withdrawal, confirmation and transaction rollback | analysis.run + resource |
| POST | `/v2/plan-cache/invalidate/scope` | Supabase | analysis.run | workspace + resource | action grantee | destructive / mixed | — | unverified | foreign resource, scope change and grant withdrawal, confirmation and transaction rollback | analysis.run + resource |

## query_history.routes

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| GET | `/v2/query-history` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| GET | `/v2/query-history/training-export` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| PATCH | `/v2/query-history/{entry_id}/feedback` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/v2/query-history` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |

## schema_intelligence.routes

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| GET | `/v2/schema-intelligence/{dataset_id}/candidates` | Supabase | analysis.run | workspace + dataset links | action grantee | read / check | 404 × 1 | unverified | foreign resource, scope change and grant withdrawal | analysis.run + workspace |
| GET | `/v2/schema-intelligence/{dataset_id}/duplicate-columns` | Supabase | analysis.run | workspace + dataset links | action grantee | read / check | 404 × 1 | unverified | foreign resource, scope change and grant withdrawal | analysis.run + workspace |
| GET | `/v2/schema-intelligence/{dataset_id}/relationships` | Supabase | analysis.run | workspace + dataset links | action grantee | read / check | 200 × 1, 404 × 1 | unverified | foreign resource, scope change and grant withdrawal | analysis.run + workspace |
| GET | `/v2/schema-intelligence/{dataset_id}/roles` | Supabase | analysis.run | workspace + dataset links | action grantee | read / check | 200 × 2, 404 × 1 | unverified | foreign resource, scope change and grant withdrawal | analysis.run + workspace |

## secure_excel.routes

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| GET | `/excel/ping` | Supabase | analysis.run | workspace + resource | action grantee | read / check | 200 × 1 | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| GET | `/excel/powerbi/ping` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| GET | `/excel/powerbi/transform/list` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| GET | `/excel/transform/list` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| GET | `/v1/conversation/state/{session_id}` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| GET | `/v1/conversation/summary/{session_id}` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
| POST | `/excel/detail-analysis` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/excel/interpret` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/excel/meta` | Supabase | data.view | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | data.view + resource |
| POST | `/excel/query` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | 200 × 2 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/excel/session` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | 200 × 1 | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/v1/assistant/meta` | Supabase | data.view | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | data.view + resource |
| POST | `/v1/conversation/reset/{session_id}` | Supabase | analysis.run | workspace + resource | action grantee | destructive / mixed | — | unverified | foreign resource, scope change and grant withdrawal, confirmation and transaction rollback | analysis.run + resource |
| POST | `/v1/conversation/state/update` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/v1/conversation/suggestions` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |
| POST | `/v1/conversation/transaction/{session_id}/restore` | Supabase | analysis.run | workspace + resource | action grantee | destructive / mixed | — | unverified | foreign resource, scope change and grant withdrawal, confirmation and transaction rollback | analysis.run + resource |
| POST | `/v1/conversation/transaction/{session_id}/snapshot` | Supabase | analysis.run | workspace + resource | action grantee | write or compute | — | unverified | foreign resource, scope change and grant withdrawal, side-effect isolation | analysis.run + resource |

## sql_cache.routes

| Method | Route | Authentication | Permission or workflow gate | Scope | Applicable roles | Effect | HTTP counts | Selected checks | Remaining checks | Dispatch gate |
|---|---|---|---|---|---|---|---|---|---|---|
| GET | `/v2/sql-cache/lookup` | Supabase | analysis.run | workspace + resource | action grantee | read / check | — | unverified | foreign resource, scope change and grant withdrawal | analysis.run + resource |
