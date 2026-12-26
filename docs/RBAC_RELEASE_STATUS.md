# PR 412 release decision

**Release blocked.** This review made no production changes or deployment, sent no support request and used no hosted accounts. The PR remains a draft.

## Phase 3 — NO-GO

One additional mailbox workflow has partial evidence. No completed 20-route batch or fully verified protected route. Re-run the inventory and disposable Auth suite for additional batches. See [fixture and Flutter remediation](RBAC_BASELINE.md) and [approval-only recovery](AUTHORIZATION_RECONCILIATION.md). Tests on this draft use the Phase 2 base. Main advanced separately to d05a091314346306b2961cd3e26028ec8ca9e02e. A combined revision still needs verification. Production is unchanged.

## Phase 2

Merged main cffd3b11d30058ee8f9bb21f628d07d32ca90736 into the draft in 81938362. Two self-service routes now have partial evidence from 18 local HTTP assertions across active, suspended and removed states. No protected endpoint is fully verified. See the [role review](RBAC_REVIEW.md), [baseline classifications](RBAC_BASELINE.md) and [local privilege results](AUTHORIZATION_RECONCILIATION.md). The PR description records the exact tested head. Hosted evidence, provider intervention and historical provenance remain outstanding.

## Earlier revisions

Merge 50af6b8a brought main b67f57b5b1bd893e1f74625b92f779c3cb1aa9d5 into f1826871dc6ec8dd35d1451e79bfe3ac04819a1c without rewriting history. The following earlier comparisons are historical. The fetched PR head was 68297be48f5ac8b246df20384731bd0f0ff0c101. The branch was one commit behind main at 9e773945ad72b25cf5e20defd06e74bca5f533b3. Merge 343b56988c8bccced39b48ee873d686bb2457288 integrated the Telegram menu update. Main advanced during verification. Merge ecaa50b52d9a122b41dabdf52c13013c03f95aee integrated the mixed Telegram purchase change at 2ab92d6b1dfaa82fa16b46781b88b79a050fd8aa. Merge 5978698ffbabbbeaf3b102924554c37c39da60fc then integrated cf7b4982918b482d353b47940c716283d5af146e, the Telegram PDF preview. Merge e70768b6f4b97bbfef350daacf2a7067822f06ea integrated fd8709cedd792b5243cc5567a98241ef8758773b, the owner Telegram test-mode daily cutoff update. None of the incoming changes touched numbered migrations, Flutter or the authorization model. All four merges preserved the PR history. The comparison was zero behind after reconciliation.

## Evidence by disposition

| Classification | Routes | Scope |
|---|---:|---|
| Verified | 5 | Intentional public health, ping, root and build contracts. Anonymous responses have the expected fields. |
| Partially verified | 91 | Selected handler or service assertions only. No protected route has a full release certification. |
| Unverified | 87 | No mapped workflow proof. Each still needs a real operational control, denials and state checks. |
| Total | 183 | See the [inventory](HTTP_AUTHORIZATION_INVENTORY.md). |

The serial pytest run observed 76 templates. This count overlaps the workflow rows and excludes the separate Docker suite. Registration, 183 dispatch decisions and 360 checks against an inert downstream cannot certify protected operations. Remaining checks in each row are additive to the common role and effect checks in the inventory.

- 81e4da24dd27c65542e86ee16318f51478463f2f adds test_public_contract, test_cancel_http_requires_matching_claim_and_preserves_other_transactions and test_diagnostic_owner_http_scope_and_export. The PostgreSQL test reproduced an untyped nullable branch parameter on authorized admin reads. A text cast resolved it. Tenant and internal support controls are detailed in the [role review](RBAC_REVIEW.md).
- a97e5cd94933a68bf5a0589808497602f38b7a1b adds test_session analytics, conversation, manager grant and dataset checks in tools/local_session_case.py. An initial download fixture lacked the physical table. After adding the table, the export still contained literal backslash line endings. Using CSV record terminators made the authorized response match the physical column and row. Shared viewers can read during the grant and lose access on expiry or withdrawal in this fixture.
- b2d3d98e5bb028ce5ca07d2b350e0b2caf4fe459 adds the upload controls described in the inventory. See the follow-up below for publication and pending decisions. A nonexistent proposal ID used for early role rejection does not establish safe transitions on pending records.


## Publication and copy evidence at 65198cd27c58af58fdb4456fe89f11a4e7e2fefa

Run `python tools/local_session_check.py` for test_session and verify_publication. The local Auth run completed with cleanup. The assigned branch head published two versions. A granted manager submitted two proposals. The head rejected one and approved the next. Both the manager and same-organization owner received 403 on both decisions. These are observed workflow restrictions requiring policy review. Retained rejected rows now reserve their version numbers. Concurrent writers remain untested.

The head read the approved value through both copy endpoints. Anonymous and unshared external viewer reads were denied. Denials compare membership, assignments, grants, copies, proposals, audit events, registry, physical rows and local CSV bytes. Injected failure before archive removal preserved the snapshot. Retry cleared the archive and marked the dataset deleted. Real PostgreSQL and Supabase Auth ran locally. The temporary filesystem substituted for the Storage SDK transport. Partial multi-object failure, hosted Storage policies and cross-tenant copy transfers still need independent evidence.

## Historical commands and results

Run from the repository root using the isolated environment in [the baseline comparison](RBAC_BASELINE.md). For the combined suite unset DATABASE_URL, set both AUTHZ_TEST_DATABASE_URL and INSIGHTFLOW_TEST_POSTGRES_URL to the loopback PostgreSQL 16 insightflow_authz_test database, and EXCEL_HANDOFF_TEST_DATABASE_URL to excel_handoff_test. The local test setup recreates disposable schemas.

~~~text
python -m pytest -p tools.observe_http_tests tests -q -rs --tb=short
python -m pytest tests/test_telegram_expenses.py tests/test_telegram_private.py tests/test_http_authorization_inventory.py -q --tb=short
python tools/local_session_check.py
psql -h 127.0.0.1 -p 56349 -U postgres -d insightflow_authz_test -X -v ON_ERROR_STOP=1 -f tools/verify_0046_and_defaults.sql
~~~

- Backend on 5978698ffbabbbeaf3b102924554c37c39da60fc had 1,443 passes, 45 skips, 586 warnings and eight passing subtests. The disposable Auth test ran separately, with real Auth and PostgreSQL 17, no hosted credentials and cleanup reported. Its checks are not added to pytest counts.
- After the last Telegram-only merge, the targeted Telegram and inventory rerun had 323 passes, zero skips and 379 warnings. The counts overlap the earlier suite. The full suite was not rerun locally after that merge.
- The read-only SQL file ran successfully on local PostgreSQL 16. The combined suite includes 0046 replay, idempotency and rollback tests. They cannot establish production history.
- See [exact failure IDs and commands](RBAC_BASELINE.md). Compare the 33 additionally enabled database tests separately from the combined skips. CI check links and the final documentation commit are recorded on [PR 412](https://github.com/PritishMete/data_analysis/pull/412/checks). No production workflow was manually dispatched.

## External blockers

1. **0046 provenance.** Prior read-only evidence found nine affected relations with client TRUNCATE and no matching ledger entry. No current hosted catalog access was available. Retrieve dated SQL execution and subsequent grant records, or obtain a formal provenance exception. Require fresh preflight and separately approved forward recovery. No new migration is warranted by the available evidence.
2. **Provider defaults.** The project owner must obtain Supabase confirmation of global and schema defaults, effective inherited access and future-object checks. The [handoff](AUTHORIZATION_RECONCILIATION.md) includes expected results and rollback requirements.
3. **Hosted staging.** No identified isolated hosted project was available. Supply the non-resetting staging API, isolated data and account cleanup capability described in the handoff. Local refresh success after suspension is compatible with denied tenant access. Explicit logout is a separate test.

## Remaining application work

Complete the remaining per-row cases, especially concurrent uploads, physical and archived storage failures, copy and proposal transitions, administration, additional professional roles, and ownership checks across conversation and analytics resources. Use independent fixtures for both sides of each boundary and verify denied requests leave the expected database, object and audit state intact. No unverified operation is exempt from these requirements.

### Unverified route families

| Modules | Entries | Required fixture or action |
|---|---:|---|
| dataset_storage.routes | 2 | Use an isolated storage account or approved local equivalent for upload reservation and completion. |
| firebase_authz.management_routes | 13 | Seed assigned and unassigned staff, manager changes, pending requests and delegated copies. Compare target relations and event history after each operation. |
| firebase_authz.routes | 17 | Exercise registration, profile, invitation, resource, role and cleanup workflows with disposable identities and captured delivery effects. |
| main and ai_routes | 43 | Use local workbook, session and analysis fixtures with isolated output directories and disabled remote execution. Establish the authorized output for each alias. |
| secure_excel.routes | 6 | Run workbook analysis and assistant metadata controls with separate local sessions and verify state snapshots. |
| firebase_authz.admin_diagnostics | 2 | Prove session issuance and authenticated event attribution with persisted records. |
| email_unsubscribe, captcha and personal_expenses | 4 | Use isolated proof and consent fixtures and a private expense ledger. Verify provider and delivery effects separately. |

These are missing cases, not findings of unauthorized access. The inventory gives each route's expected gate and scope. No blanket exemption or substitute status code was used.
