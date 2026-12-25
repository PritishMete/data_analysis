# PR 412 release assessment

**Release blocked.** Reviewed from 76cd0d6626aed8ef464347dec84bb9611838128f. No production changes.

| Area | Disposition | Evidence and exit condition |
|---|---|---|
| Registration and anonymous dispatch | Resolved and verified locally | 56ae27d25d75f066b01a0875a372abf677e0204c, tests/test_http_authorization_inventory.py, test_all_registered_routes_have_a_review_record and test_dispatch_contract. Registration equality plus 183 anonymous middleware decisions. |
| Operation authorization | Partially resolved | [Inventory](HTTP_AUTHORIZATION_INVENTORY.md) and [role matrix](RBAC_REVIEW.md). The combined run recorded responses on 56 templates. For the other 127, no APIRoute response was counted. Neither count certifies operation permissions. Complete remaining per-row handler, resource, permission transition, role and effect assertions. |
| Local membership and refresh | Resolved and verified for the specified local cases | da3c89ff3cf13f5baa77c8d087110e70e4ad2fc0, tools/local_session_case.py test_session. Three operations denied with prior and rotated tokens. Control user still active. Logout blocked subsequent refresh. See [session report](AUTHORIZATION_RECONCILIATION.md). |
| Hosted revocation | Not verified | Require an isolated hosted staging exercise for environment parity. Local membership changes preserved provider refresh. |
| Migration 0046 | Partially resolved | Rechecked both ledgers and effective rights with tools/verify_0046_and_defaults.sql. Nine of ten still have client TRUNCATE. Obtain archived deployment evidence or an explicit historical exception and a separately approved forward rehearsal. |
| Provider defaults | Blocked by external intervention | [Checklist and preflight](AUTHORIZATION_RECONCILIATION.md). Require provider creator-specific decisions and future-object results. No provider DDL attempted. |

## Evidence boundaries

At da3c89ff3cf13f5baa77c8d087110e70e4ad2fc0 the two new tests in tests/test_authz_assignment_index_postgres.py verify scoped directory reads and audit failure rollback as detailed in the role review. They cover database state for selected workflows. File storage, exports, archive, bulk changes, alternate handlers and concurrency remain incomplete. Verify each using intended fixtures and before/after comparisons for rows, grants, files and audit events. Include active role changes, scope withdrawal and expiry. Do not use rejection status alone to close a row.

At 56ae27d25d75f066b01a0875a372abf677e0204c, python tools/local_session_check.py ran test_session with four middleware checks per named gate using local Auth. All 90 allowed the active branch head with fixture grants to reach an inert handler and denied a foreign workspace, suspension and removal. The first expanded run timed out at 180 seconds. The completed run used four workers and a 600-second limit. The middleware checks exclude 88 handler decisions and five public entries. Ten inventory rows have selected workflow evidence. The other 173 lack a mapped workflow assertion in this review.

## Baseline comparison

- Combined backend with disposable PostgreSQL 16 and Excel integration increased from 1,220 to 1,406 passes. Both runs had 45 skips, 260 warnings and eight passing subtests. The increase is 183 dispatch cases, one inventory guard and two PostgreSQL tests.
- A separate baseline run enabled 33 database tests from that skipped group. Eight passed and 25 failed with identical failing IDs on unchanged main 4fb7bfba4ddf4dca1b798715ce99a8b5f0664def. The failures involve registration signatures, retired employee references, principal identifiers and invitation role expectations. They still limit integration confidence. Twelve other skips remain outside this comparison.
- Flutter baseline had 457 passes and 11 failures. Rerunning the affected files on that main commit reproduced all 11 IDs, with 13 passes. Analysis reported 103 warnings, 660 informational issues and zero errors. No Flutter or application runtime code changed during this verification pass.
- The comparisons separate inherited failures from new results. They do not waive failures. Review PR checks separately before release.
