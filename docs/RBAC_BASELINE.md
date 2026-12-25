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

- `tests/test_employee_profiles.py::test_invitations_do_not_reserve_employee_ids_until_acceptance`
- `tests/test_employee_profiles.py::test_registration_persists_branch_head_profile_and_assignment`
- `tests/test_employee_profiles.py::test_sensitive_profile_requires_users_manage_and_is_cross_company_scoped`
- `tests/test_management_domain.py::test_branch_head_population_is_branch_scoped_and_all_scope_binds_are_supplied`
- `tests/test_management_domain.py::test_cross_company_mutations_and_invalid_members_are_rejected`
- `tests/test_management_domain.py::test_invitation_visibility_is_recipient_private_and_branch_head_scoped`
- `tests/test_management_domain.py::test_management_reads_are_organization_scoped`
- `tests/test_management_domain.py::test_manager_assignment_conflict_replacement_and_audit_are_atomic`
- `tests/test_management_domain.py::test_manager_scope_and_team_lead_reporting_relationships`
- `tests/test_management_domain.py::test_unauthorized_suspended_removed_and_invalid_targets_are_rejected`
- `tests/test_supabase_provider.py::test_dataset_and_working_copy_authorization_is_workspace_scoped`
- `tests/test_supabase_provider.py::test_supabase_account_cleanup_revokes_authorization_metadata_transactionally`
- `tests/test_supabase_provider.py::test_supabase_authorization_context_preserves_suspended_membership`
- `tests/test_supabase_provider.py::test_supabase_invitation_acceptance_membership_and_role_are_transactional`
- `tests/test_supabase_provider.py::test_supabase_invitation_rejects_cross_company_active_member`
- `tests/test_supabase_provider.py::test_supabase_invitation_rejects_expired_and_revoked`
- `tests/test_supabase_provider.py::test_supabase_invited_member_reports_incomplete_profile_to_auth_gate`
- `tests/test_supabase_provider.py::test_supabase_legacy_registration_alias_uses_transactional_provider`
- `tests/test_supabase_provider.py::test_supabase_management_approved_employee_and_delegation_are_scoped`
- `tests/test_supabase_provider.py::test_supabase_registration_allows_special_branch_identifier_characters`
- `tests/test_supabase_provider.py::test_supabase_registration_persists_branch_head_context`
- `tests/test_supabase_provider.py::test_supabase_registration_rejects_duplicate_active_branch_identifier`
- `tests/test_supabase_provider.py::test_supabase_registration_rejects_existing_active_membership`
- `tests/test_supabase_provider.py::test_supabase_registration_rejects_invalid_organization_or_branch_names`
- `tests/test_supabase_provider.py::test_supabase_registration_rolls_back_when_final_registration_stage_fails`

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
