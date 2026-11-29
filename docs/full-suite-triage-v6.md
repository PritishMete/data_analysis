# InsightFlow v6 full-suite triage

Date: 2026-11-29
Branch: `codex/full-suite-triage-v6`
Worktree: `D:\OneDrive - Talview\Documents\ChatGPT\InsightFlow 2\worktree-full-suite-triage-v6`

## Scope

This branch owns test execution, baseline comparison, and non-overlapping triage notes only. Middleware, acceptance, transport, and caller-migration files were not edited. No remote, production, QA, workflow, configuration, secret, or database changes were made.

## Reproduction

Command, from the clean integration-base worktree:

```powershell
python -m pytest -q --disable-warnings
```

Base SHA: `62641340598bca75de90e254c0cac2f2a2abde7c`
Observed: **999 passed, 29 failed, 69 skipped, 10 errors**, 8 subtests passed, 53.50s.

Command, from the existing v5 acceptance worktree (read-only comparison):

```powershell
python -m pytest -q --disable-warnings
```

v5 SHA: `d843e987` (`codex/oracle-authorization-acceptance-retest-v5`)
Observed: **1005 passed, 29 failed, 88 skipped, 10 errors**, 8 subtests passed, 71.02s.

The requested v5 total of `1004 passed / 29 failed / 70 skipped / 10 errors` was not reproducible from the available local v5 worktree. The v5 worktree adds five acceptance-test files relative to the integration base; those account for the six additional passes and nineteen additional skips. The failure and error counts are unchanged.

## Classification

- **Baseline / pre-existing:** all 29 failures reproduce on both the integration base and v5. They are concentrated in legacy unauthenticated endpoint tests receiving HTTP 401, including `test_smart_query_error_handling.py`, `tests/test_chat_reasoning.py`, `tests/test_detail_upload.py`, `tests/test_learning_bridge.py`, `tests/test_memory_engine_exporters.py`, `tests/test_secure_excel_privacy.py`, and `tests/test_secure_excel_query_fixes.py`.
- **Environment:** all 10 errors are PostgreSQL setup failures because `AUTHZ_TEST_DATABASE_URL` is unset. The tests fail explicitly rather than silently skipping. Local SQLite also reports missing `query_history` and `platform_backend_events` tables while those unauthenticated requests are handled.
- **Regression:** none established by this triage. The 29/10 shape is identical between the base and v5 comparison run.
- **Unresolved:** the exact historical `1004/29/70/10` total and the intended authenticated/local-fixture setup for the legacy endpoint tests require the originating v5 run metadata or an approved disposable PostgreSQL/auth fixture. No in-scope fix is justified.

## Files and commands

Changed on this branch: this file only.
Not committed: raw pytest logs were written outside the repository at `full-suite-triage-v6-pytest.log` and `full-suite-triage-v6-v5.log`.

No Flutter suite was run because the requested baseline counts correspond to the Python pytest suite; Flutter remains outside this comparison.
