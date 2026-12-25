# Matched baseline for PR 412

Main b67f57b5b1bd893e1f74625b92f779c3cb1aa9d5 with python -m pytest tests -q -rs --tb=short had 1245 passes, 45 skips and eight passing subtests. Database preparation passed, then 8 passed and 25 failed. Flutter had 459 passes and 11 failures. See PR #412 for the matching revision run.

Previous comparison point for the database suites is main fd8709cedd792b5243cc5567a98241ef8758773b and PR e70768b6f4b97bbfef350daacf2a7067822f06ea. Main cf7b4982918b482d353b47940c716283d5af146e and PR 5978698ffbabbbeaf3b102924554c37c39da60fc also produced these results. The same comparison against main 9e773945ad72b25cf5e20defd06e74bca5f533b3 had the same failing IDs. Later Docker tests and documentation do not change the Flutter app or these database files.

Run each checkout from the repository root with disposable PostgreSQL 16. Set AUTHZ_TEST_DATABASE_URL to the loopback insightflow_authz_test database. Leave DATABASE_URL unset for preparation, then point it at that same disposable database for the second command. The preparation fixture resets its schemas. Never use a hosted database.

~~~text
python -m pytest tests/test_authz_assignment_index_postgres.py -q -k explicit_migration_runner_and_startup --tb=short
python -m pytest tests/test_employee_profiles.py tests/test_management_domain.py tests/test_supabase_provider.py -q --tb=short
~~~

Preparation passed once per run. The database comparison was 8 passed, 25 failed and zero skipped on each checkout. All 25 failing IDs matched. The failures are still open. A matching baseline does not establish correct access control.

## Shared database failures

- `tests/test_employee_profiles.py::test_invitations_do_not_reserve_employee_ids_until_acceptance` Obsolete test fixture. The invitation requests the retired employee role.
- `tests/test_employee_profiles.py::test_registration_persists_branch_head_profile_and_assignment` Unresolved response contract. The provider nests principal_id under branch_head. The decryption assertion reads a top-level key.
- `tests/test_employee_profiles.py::test_sensitive_profile_requires_users_manage_and_is_cross_company_scoped` Obsolete test fixture. The retired employee role violates the role foreign key.
- `tests/test_management_domain.py::test_branch_head_population_is_branch_scoped_and_all_scope_binds_are_supplied` Obsolete test fixture. The retired employee role violates the role foreign key.
- `tests/test_management_domain.py::test_cross_company_mutations_and_invalid_members_are_rejected` Obsolete test fixture. The retired employee role violates the role foreign key.
- `tests/test_management_domain.py::test_invitation_visibility_is_recipient_private_and_branch_head_scoped` Obsolete test fixture. The retired employee role violates the role foreign key.
- `tests/test_management_domain.py::test_management_reads_are_organization_scoped` Obsolete test fixture. The retired employee role violates the role foreign key.
- `tests/test_management_domain.py::test_manager_assignment_conflict_replacement_and_audit_are_atomic` Obsolete test fixture. The retired employee role violates the role foreign key.
- `tests/test_management_domain.py::test_manager_scope_and_team_lead_reporting_relationships` Obsolete test fixture. The retired employee role violates the role foreign key.
- `tests/test_management_domain.py::test_unauthorized_suspended_removed_and_invalid_targets_are_rejected` Obsolete test fixture. The retired employee role violates the role foreign key.
- `tests/test_supabase_provider.py::test_dataset_and_working_copy_authorization_is_workspace_scoped` Obsolete test fixture. Registration omits eight required profile fields.
- `tests/test_supabase_provider.py::test_supabase_account_cleanup_revokes_authorization_metadata_transactionally` Obsolete test fixture. Registration omits eight required profile fields.
- `tests/test_supabase_provider.py::test_supabase_authorization_context_preserves_suspended_membership` Obsolete test fixture. Registration omits eight required profile fields.
- `tests/test_supabase_provider.py::test_supabase_invitation_acceptance_membership_and_role_are_transactional` Obsolete test fixture. Registration omits eight required profile fields.
- `tests/test_supabase_provider.py::test_supabase_invitation_rejects_cross_company_active_member` Obsolete test fixture. Registration omits eight required profile fields.
- `tests/test_supabase_provider.py::test_supabase_invitation_rejects_expired_and_revoked` Obsolete test fixture. Registration omits eight required profile fields.
- `tests/test_supabase_provider.py::test_supabase_invited_member_reports_incomplete_profile_to_auth_gate` Obsolete test fixture. Registration omits eight required profile fields.
- `tests/test_supabase_provider.py::test_supabase_legacy_registration_alias_uses_transactional_provider` Obsolete test fixture. Registration omits eight required profile fields.
- `tests/test_supabase_provider.py::test_supabase_management_approved_employee_and_delegation_are_scoped` Obsolete test fixture. Registration omits eight required profile fields.
- `tests/test_supabase_provider.py::test_supabase_registration_allows_special_branch_identifier_characters` Obsolete test fixture. Registration omits eight required profile fields.
- `tests/test_supabase_provider.py::test_supabase_registration_persists_branch_head_context` Obsolete test fixture. Registration omits eight required profile fields.
- `tests/test_supabase_provider.py::test_supabase_registration_rejects_duplicate_active_branch_identifier` Obsolete test fixture. Registration omits eight required profile fields.
- `tests/test_supabase_provider.py::test_supabase_registration_rejects_existing_active_membership` Obsolete test fixture. Registration omits eight required profile fields.
- `tests/test_supabase_provider.py::test_supabase_registration_rejects_invalid_organization_or_branch_names` Obsolete test fixture. Registration omits eight required profile fields.
- `tests/test_supabase_provider.py::test_supabase_registration_rolls_back_when_final_registration_stage_fails` Obsolete test fixture. Registration omits eight required profile fields.

## Flutter comparison

Run in apps/flutter_app on the LF checkout of each commit. The offline dependency resolutions matched after line-ending normalization. Generated lockfile changes are excluded.

~~~text
flutter pub get --offline
flutter test --no-pub --reporter expanded
~~~

The PR Flutter run started at ecaa50b52d9a122b41dabdf52c13013c03f95aee and finished after the Telegram-only merge. All compared PR revisions have the same Flutter tree 23990281b5c1898598cd26165c4c3d7b5d01fbdd. Main revisions 2ab92d6b, cf7b4982 and fd8709ce have tree 4ce592eb451bea888edf4e102c8c700546200895. Main had 458 passes and 11 failures. The PR had 459 passes and 11 failures. No skips were reported. The PR includes an additional management contract test. All failure IDs matched, including the system status test compilation error involving two LiquidGlassSettings import paths. A preliminary CRLF checkout of 9e773945 had 457 passes and 12 failures. The extra figma_dataset_upload_contract_test.dart geometry assertion depends on literal LF text. An LF checkout of the same commit eliminated that difference without changing source.

## Shared Flutter failures

- `analyst_suggestions_test.dart: renders contextual suggestions and dispatches exact query`
- `analyst_suggestions_test.dart: session summary renders scope filters history and reports`
- `app_background_contract_test.dart: one historical TechAnimatedBackground is shared across application screens`
- `chat_composer_test.dart: expands, caps height, sends and collapses`
- `chat_message_surface_test.dart: both senders use flat glass in a scrolling list (detailed: false)`
- `chat_message_surface_test.dart: both senders use flat glass in a scrolling list (detailed: true)`
- `company_registration_auth_entrypoint_test.dart: Supabase auth-state stream restores the current session safely`
- `company_registration_auth_entrypoint_test.dart: company registration posts to the authoritative bootstrap endpoint`
- `managed_dataset_upload_progress_test.dart: dataset preview limits input to header and ten rows and pads missing values`
- `phase3_issue_fix_contract_test.dart: company registrant routes to ManagementShell, not legacy management`
- `system_status_widget_test.dart`


## Phase 2 failure analysis

Base cffd3b11d30058ee8f9bb21f628d07d32ca90736. The three additional database suites stop before most authorization assertions. Follow up with current profile fixtures and explicit supported role cases, keeping retired-role rejection as its own contract. Confirm the registration response schema before changing the decryption test.

Flutter classifications below cover the identifiers above. No application design changes were made.

| Test group | Count | Classification and evidence |
|---|---:|---|
| app_background_contract | 1 | Unresolved. Literal alpha 0.18 absent. Confirm intended theme. |
| analyst_suggestions, chat_message_surface, chat_composer | 5 | Existing confirmed contract mismatch. Expected 14.67, observed 20.0. Ownership of the visual specification needs confirmation. |
| company_registration_auth_entrypoint | 2 | Unresolved. Assertions require the old GitHub Pages redirect literal and a specific initial session yield. Verify runtime redirect and restoration before replacing either expectation. |
| managed_dataset_upload_progress | 1 | Unresolved. Missing literal rowIndex loop. Exercise padding and row limits by behavior. |
| phase3_issue_fix_contract | 1 | Unresolved. Missing literal management_shell import. Exercise navigation before treating as obsolete. |
| system_status_widget | 1 | Existing confirmed compilation defect in the test target. LiquidGlassSettings resolves through two import paths at management_shell.dart. Compare release build separately. |

The combined backend run skipped 33 DATABASE_URL cases rerun separately, nine RTDB emulator tests, one external student runtime test, one live learning bridge and one generated standalone Flutter output check. Classify these skips as environment-dependent. Never point the database fixtures at a hosted database.

## Phase 3 remediation at 8e056c5294b4d58742e3d41736c8c6f4e15fa57b

Historical failures above are preserved. The three database suites passed 33/33 after migration preparation. Tests now supply verified identity and profile attributes, use the nested branch_head principal, model current invitation delivery with an offline transport, use migration 0031's data_analyst successor, seed sibling branches independently and verify scope via persisted assignment IDs. Migration 0033 permits multiple managers. Repeated assignment must be idempotent and ambiguous replacement must fail. A real reporting update lacked the org bind. The fix uses the actor's organization and a fresh session verifies the persisted reporting line. Delegation exercises an assigned lead and selected dataset and rejects dataset.share.

Chat widgets now use the existing flatGlassSettings instead of workspace settings. Package imports resolve a duplicate Dart type. Test expectations follow the AuthGate refresh path, configured redirect, current session stream, current background painters and preview table with empty cell padding. The row-limit assertion runs the byte parser. Source contracts alone do not demonstrate runtime OAuth success. No authentication provider or policy changed.
