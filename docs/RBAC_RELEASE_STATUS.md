# PR 412 release assessment

**Release remains blocked.** Starting head 9d543199a6a5fce9b40e9e39b01ee7bfcd1a7343 was three commits behind main. Merge d74adc68035732161a37cb776d70e67521e0805a incorporated main e7f9714b55ef702daf7ea6c6f7e6fb8428b4769d into this draft branch only.

| Area | Status | Evidence or next action |
|---|---|---|
| Route inventory | Verified locally | All 183 pairs matched the registry. test_all_registered_routes_have_a_review_record and test_dispatch_contract at 56ae27d25d75f066b01a0875a372abf677e0204c were rerun after reconciliation. |
| Handler authorization | Partially verified | 61 inventory rows recorded responses in the serial suite with the final directory rerun. 27 have selected workflow evidence including Docker. The other 156 have no mapped workflow proof. These groups overlap. No endpoint has been certified for every applicable scenario. |
| Management | Partially verified | f54ec6a592c5e515e09b17e4f8ee97f13b45e773 adds directory and location tests. See the [role matrix](RBAC_REVIEW.md) for exact actor and state assertions. |
| Auth transitions and dataset denial | Partially verified | 33e4e2f0a78edcb7b9eca20ce8a820f7b9d9ab37, tools/local_session_case.py test_session. See [local evidence](AUTHORIZATION_RECONCILIATION.md). Hosted staging remains unverified. |
| 0046 | Partially verified | f54ec6a592c5e515e09b17e4f8ee97f13b45e773, test_dataset_control_table_migration_removes_only_client_truncate. Local replay and savepoint rollback passed. Retrieve archival DDL evidence or approve a provenance exception. Require fresh target preflight and a change window before any forward action. |
| Supabase defaults | Blocked by external intervention | Provider response and staging canaries required. [Support checklist](AUTHORIZATION_RECONCILIATION.md) prepared. |

## Reproduction

Run from the repository root with the existing disposable database fixtures. The serial suite used PostgreSQL 16 with AUTHZ_TEST_DATABASE_URL and INSIGHTFLOW_TEST_POSTGRES_URL pointing to insightflow_authz_test, and EXCEL_HANDOFF_TEST_DATABASE_URL pointing to excel_handoff_test. Never use a hosted database for these tests.

~~~text
python -m pytest -p tools.observe_http_tests tests -q -rs --tb=short
python -m pytest -p tools.observe_http_tests tests/test_authz_assignment_index_postgres.py -q -k "directory_http or dataset_control_table or reapplication or inherited_privilege" --tb=short
psql -h 127.0.0.1 -p 56349 -U postgres -d insightflow_authz_test -X -v ON_ERROR_STOP=1 -f tools/verify_0046_and_defaults.sql
python tools/local_session_check.py
~~~

- Combined run before final location write additions and rollback extension had 1,422 passes, 45 skips, eight passing subtests and 532 warnings. The final focused run had four passes and 16 deselected. Do not add these results together. The SQL script exited successfully locally.
- The first location write fixture failed because the active head assignment lacked a matching member role. The corrected positive fixture matches the two current records. The directory read case still covers stale role rows. The original downgrade fixture referenced the role removed in migration 0031. The current test uses its mapped data_analyst role.
- The previous comparison against 4fb7bfba recorded 25 of 33 additional database cases failing and 11 Flutter failures, also reproduced on that main. Those suites were not rebaselined against e7f9714b. They remain open limitations. No tests were removed.

## Outstanding operations

Use the [inventory](HTTP_AUTHORIZATION_INVENTORY.md) row by row. The remaining work includes positive storage fixtures and failure rollback for original versions, copies, approvals, downloads and deletion, branch and section decisions for grants and bulk exports, conversation and cache lifecycle, SQL and memory operations, diagnostics administration, handoff transitions, and all remaining eligible and ineligible roles. Keep checks of database, audit and actual storage state separate. HTTP observations alone and inert middleware checks do not satisfy this requirement.
