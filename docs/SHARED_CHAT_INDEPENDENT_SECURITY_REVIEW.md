# InsightFlow shared chat independent security review

[PR #437](https://github.com/PritishMete/data_analysis/pull/437) was open and unmerged. Local HEAD and the remote PR head matched `a4d1516297bc7c5ff01f330b954c9c4a4511e266` on `feature/shared-telegram-web-ai-chat`, targeting `main` at `c90b71decfaefe9edc1cb82995e2de7eacb31bf4`. All line references use that head.

## Decision basis and scope

The original Telegram identity substitution defect is addressed. Two other conditions prevent sign-off under the requested exact-identity and revocation requirements. A second authorized subject mapped to the same principal can read that principal's shared history, and an assignment can be revoked during inference without preventing the answer from being stored and returned.

Reviewed the shared FastAPI endpoint, Flutter caller, Telegram dispatch, NVIDIA client, authentication and RBAC resolution, encrypted storage, optional SQL, runner and tests. Reran the checked-in tests and exercised additional scenarios with synthetic data on disposable PostgreSQL 16. No production actions, live credentials, external messages, migration against a hosted project, application edits or releases. No critical defect confirmed. Severity reflects the requested policy. The tests do not establish that any production user was affected.

## Findings and scoped recommendations

### High H1 — History ownership is broader than the authorizing Supabase subject

`memory_engine/shared_chat.py`, `web` lines 194–204 and `thread` lines 82–120, 143–190. Also `migrations/0001_authz_supabase.sql` lines 6–14 and `migrations/optional/shared_chat_v1.sql` lines 2–12.

The website checks its own verified subject, but the conversation key, encryption associated data, active conversation and link row are scoped by principal and workspace. Only Telegram checks the stored link subject for history. The identity schema allows two provider subjects per principal. An active second subject has authority over the same history even before a fresh Telegram link. Flutter's per-account widget key does not alter the backend owner.

**Observed.** Using the PostgreSQL fixture's two active subjects for one synthetic principal/workspace, sent a marker via the linked Telegram handler with a mocked completion. Called the website handler with the second subject's simulated verified claims and the same authorized scope. It returned the marker and a connected state. This exercised the real database and RBAC resolver downstream of authentication, not the full JWT flow. No cross-principal or cross-workspace read was demonstrated. The existing replacement test explicitly expects continuity after relinking.

**Recommendation.** Define whether the principal is the legal owner across identities. For the requested exact-subject policy, scope history and link management by verified subject as well, or enforce one active subject and an explicit audited transfer before granting prior history. Preserve old ciphertext and deny ambiguous ownership until resolved. Test two simultaneously active subjects and access before replacement confirmation.

### High H2 — Assignment revocation can commit before the pending reply is saved

`memory_engine/shared_chat.py`, `check_access` lines 51–79, `thread` lines 100–105 and 164–190, `telegram` lines 223–282. `firebase_authz/supabase_provider.py`, `authorization_context` lines 1716–1758. `tests/test_shared_chat.py`, `test_subject_migration_and_revocation_postgres` lines 330–358.

The transaction locks identity, user, membership, workspace and organization rows. RBAC reads assignments, member roles, location/section status and role permissions without equivalent serialization. There is no final permission check after the NVIDIA call. The existing test revokes an assignment before checking access and separately attempts a conflicting identity update. It does not overlap inference with assignment removal.

**Observed.** In a disposable PostgreSQL fixture, the mocked completion used a second connection to commit removal of the active organizational assignment before returning. The first Telegram operation still returned its reply. The next history request was denied. After restoring the assignment, the answer was present in history. This proves a stale authorization decision during an already-started operation. It does not establish that a request starting after revocation was accepted or that Telegram delivered a real message.

**Recommendation.** Use a short final transaction with a verified authorization generation or equivalent serialization covering the effective RBAC dependencies, link and selected conversation. Discard obsolete responses before persistence and dispatch. Test both interfaces with a deterministic inference barrier. Distinguish already dispatched provider requests from results that can still be withheld.

### Medium M1 — Some suspensions restore the old Telegram link automatically

`migrations/optional/shared_chat_subject_v2.sql`, `private.invalidate_chat_link` and triggers lines 16–61. `memory_engine/shared_chat.py`, `check_access` and `thread` lines 51–105.

**Observed.** Organization deactivation denied history. Organization reactivation permitted the same binding without a new challenge. Removing and restoring an assignment had the same effect. The triggers cover identity bindings, organization members, workspaces and Auth users, but not organizations or assignment status. Identity removal followed by reactivation did remain denied in the repository test. No access during the inactive period was observed for a new request.

**Recommendation.** Agree which suspension events permanently terminate linking. If these events require fresh consent, invalidate affected links transactionally and add reactivation coverage for each event.

### Medium M2 — Managed role privileges and lifecycle hooks need staging verification

`memory_engine/shared_chat.py`, `check_access` lines 51–79. `migrations/optional/shared_chat_subject_v2.sql` lines 16–61.

**Observed.** An isolated role with schema usage and SELECT on both identity tables failed the locking query with PostgreSQL 42501 on identity_bindings. After allowing UPDATE on that table in the disposable database only, the operation failed with 42501 on auth.users. The fixture owner succeeds. This confirms a deployment prerequisite, not a verified failure of the hosted role.

The SECURITY DEFINER function uses an empty search path, qualified writes and revoked public/client execution. Its owner defaults to the creating role. Neither a specific trusted owner nor managed Auth trigger privileges are established by the test. Trigger failure can abort the originating account change. The AFTER UPDATE triggers run only on selected changed fields. The test schema does not reproduce all managed Auth roles, grants, existing triggers or RLS.

**Recommendation.** In isolated managed staging, verify migration owner, runtime locking permissions, trigger ownership and account create/update/ban/delete behavior. Do not grant broad Auth update privileges as a shortcut. Consider a narrowly scoped trusted database operation. Verify normal account changes still work if shared chat is disabled.

### Medium M3 — Long transactions delay revocation and reject concurrent chat operations

`memory_engine/shared_chat.py`, `lock` lines 44–49, `check_access` lines 51–79, `thread` lines 82–105 and 164–190, `web` and `telegram` transaction scopes. `telegram_nvidia.py`, `generate` and `complete` lines 117–142. `telegram_private.py`, `_claim` and `handle` lines 91–117 and 220–240.

**Observed.** The PostgreSQL test's concurrent identity update hit a 200 ms lock timeout (55P03). Holding the same conversation advisory lock on another connection caused a Telegram history request to return busy. This serializes protected rows, but a revocation waiting on those locks has not committed. An already authorized response can finish first. The inference call runs inside the transaction with a 15-second provider timeout. The webhook claims an update before processing, so a busy response can require a fresh user retry.

**Risk only.** Extended lock waits, connection-pool pressure and lock cycles involving unrelated lifecycle writers are plausible. No deadlock or production-scale slowdown was observed. The nonblocking advisory locks reduce waiting on those keys. They do not make row locks nonblocking.

**Recommendation.** Reserve work briefly, perform inference outside the transaction, then reauthorize and commit against the original link, conversation and request version. Measure contention and preserve update deduplication.

### Low L1 — Revoked connections can appear connected

`memory_engine/shared_chat.py`, `thread` lines 122–145 and 190. `apps/flutter_app/lib/features/analysis/shared_chat.dart`, shared chat state build lines 167–210.

The returned linked flag reflects the retained binding tag alone. A revoked tag is deliberately retained to deny stale commands, so a web user can see a connected label despite denial. Code-inspection finding. Show a separate revoked/relink-required state and keep disconnect available.

## Identity, integration and compatibility trace

- Website requests pass through `firebase_authz/middleware.py` (`FirebaseAuthorizationMiddleware.dispatch`, lines 179–290), `query_history/routes.py` (`_verified_scope`, line 16 onward), then `shared_chat.web`. The workspace header is a selector. Verified claims and the authoritative workspace resolver establish ownership. Action payloads reject extra identity fields. A stale web conversation identifier is rejected and switch targets must be retained in the current scope.
- `telegram_private.handle` verifies webhook and private sender eligibility and claims update IDs. Shared dispatch uses the existing bot. `shared_chat.telegram` resolves a derived sender tag. Challenge redemption creates a proof only. Confirmation requires the issuing subject, valid expiry, proof and unrevoked state. A replacement must disconnect and complete fresh linking. An unlinked sender cannot read shared history. Eligible standalone chat remains separate. The disconnect-only exception returns no messages. A request already completed or a delivered Telegram copy cannot be recalled.
- Linked history, send, switch, new, reset and status use the stored subject, active binding, Auth user and current workspace permissions. The subject query cannot substitute a second active identity. Trigger invalidation survives identity reactivation. The isolated deletion check denied history. Unlink clears the association. H1 concerns website history scope, not substitution in the corrected Telegram lookup.
- Website → Telegram and Telegram → website both use `shared_chat.thread`, the same active ID and `telegram_nvidia.complete`. Tests at `tests/test_shared_chat.py:49–73,133–147,198–248` exercise synthetic exchanges, provider input, retry, selection and reset. The additional Telegram marker reached the website handler. The original NVIDIA client and private bot remain in place. Existing standalone history is not automatically reassigned. Manual website refresh and Telegram /history are required. No instant push or live exchange verified.
- `memory_engine/private_chat.py:27–34` and `shared_chat.py:106–120,172–189` use AES-GCM with a fresh nonce and scope-associated data. Retention is the last 100 messages across threads per principal/workspace, not 100 turns per thread. Request IDs are bounded separately. Provider context can be shorter. Switching selects a retained thread and reset removes the current thread only. A new empty thread is not a permanent archive. No workbook is automatically attached by the shared chat caller.
- `apps/flutter_app/lib/features/analysis/ai_analytics_workspace.dart:77,103` gates the extra tab. `shared_chat.dart:13–38,76–101,167–170` keys state by user and workspace and checks the active scope around requests. No credential literals or new provider exposed to the browser were found in the reviewed path. No visual or live account-switching certification.

## SQL, recovery and compatibility

`migrations/optional/shared_chat_v1.sql:2–14` creates a private table keyed by principal/workspace with unique binding and challenge. V2 adds subject and revocation state, clears legacy associations without verifiable subjects, adds a subject check and index, and preserves encrypted messages. The check requires a nonempty subject when linked or pending. It is not a foreign key to Auth. RLS is enabled and PUBLIC, anon and authenticated grants are revoked. Direct client access is denied by default. The backend remains responsible for ownership because the trusted database owner can bypass ordinary RLS.

`tools/run_authz_migrations.py:103–121,639–641` runs both modules in order under a transaction, advisory lock and version history. The runner skips recorded versions. Individual SQL scripts are not independently repeatable. Fresh and legacy installs, forced interruption, rollback, rerun and preserved sentinel data passed. The isolated fixture reported 18 of 31 expected authorization tables. It is a targeted schema, not a production clone. Existing production grants, schema drift and Auth lifecycle compatibility remain unverified.

Recovery before release requires a compatible staging clone, confirmed privilege boundaries and a recorded prior application version. On a failed transaction, check history and retry the runner after correcting prerequisites. After a committed upgrade, disabling chat alone leaves database triggers installed. Retain encrypted data, revert to the previous standalone application and use a separately reviewed transaction for any required trigger removal. Require fresh links before reactivation. No rollback or deployment performed.

## Validation evidence

| Exact-head validation | Passed | Failed | Skipped |
|---|---:|---:|---:|
| Shared chat including three PostgreSQL cases | 13 | 0 | 0 |
| Telegram NVIDIA | 15 | 0 | 0 |
| Telegram PostgreSQL concurrency | 1 | 0 | 0 |
| Existing Telegram functionality | 42 | 0 | 0 |
| Private recall | 1 | 0 | 0 |
| Flutter shared chat, recall and workspace | 9 | 0 | 0 |
| Local test total | 81 | 0 | 0 |
| Flutter release web build with shared chat enabled | 1 | 0 | 0 |
| GitHub checks on reviewed SHA | 19 | 0 | 2 |

The backend run had one warning. The build and CI checks are separate from the 81 tests. GitHub checks were read from the exact commit, not retriggered. Gitleaks, Python dependency audit, OSV, PostgreSQL authorization/security and Flutter checks succeeded. The compile job is restricted to PR #183 by .github/workflows/pr183-staging-flutter.yml. Supabase Preview reported no associated database branch. Neither skip establishes managed Supabase compatibility.

The independent probes reused the synthetic PostgreSQL setup from test_subject_migration_and_revocation_postgres in memory. They used separate transactions and a stubbed model response. They are observations outside the green suite, not extra passing tests. An initial web probe with the NVIDIA feature gate off returned 404. Enabling both flags only in the isolated test process allowed the intended check. No external NVIDIA, Telegram, Supabase or hosted website request was used for the exchange. No independent live test, real provider latency, managed trigger operations or production configuration verification is claimed.

## Verdict

NOT READY FOR DEPLOYMENT REVIEW

## Remediation on PR 437 after the review of a4d1516

The verdict above applies to the original reviewed commit. The changes below are candidates for independent review. No release or managed staging validation has taken place.

| Finding | Correction | Local evidence |
|---|---|---|
| H1 | Use the verified subject, principal and workspace in the owner row, key derivation and AES-GCM associated data. Telegram resolves all three and the binding generation. | test_revoked_subject_cannot_use_replacement and exercise_security_boundaries use two active subjects with one principal. The second starts empty and disconnected, cannot switch into the first conversation and must complete a new challenge. |
| H2 | exchange authorizes before preparation, then rechecks the binding, authorization generation, history revision and current RBAC in a short write transaction. It checks authorization again before returning an answer. | The synthetic provider commits assignment removal on another connection before returning. Both source paths discard the answer. After reactivation the stored message list matches the baseline exactly. A remove-and-restore cycle during inference is also rejected. |
| M1 | shared_chat_authority_v3 adds organization, assignment, role, analysis permission, location and section invalidation and a monotonic generation on private-row changes. | The PostgreSQL scenarios require a new two-way proof after organization or assignment restoration and exercise location and section status changes. |
| M2 | Only the private link row needs a write lock. Supabase identity and authorization tables are read through the existing resolver. | A nonlogin fixture role reads the four necessary Auth columns and has no UPDATE on Auth users or identity bindings. An explicit fixture-only RLS policy scopes link access to one synthetic subject. The managed runtime role is unverified. |
| M3 | Preparation, persistence and delivery checks use separate transactions. Telegram typing and NVIDIA inference hold no database connection. A concurrent winner changes the encrypted revision. | A concurrent reader and Telegram writer finish while the website is generating. The stale website write gets a conflict. The timeout test and repeated request ID leave only the successful turns. |
| L1 | Backend status excludes revoked bindings. A refresh shows Reconnect Telegram for a retained revoked tag. Denied requests clear the previously rendered result. | PostgreSQL verifies the connection state before fresh linking. Flutter tests cover connected, revoked and denied states. |

### Database and operating boundaries

* Keep the feature off during migration. The existing runner applies v1, v2 and v3 under one history lock and transaction. V3 retires old link grants and challenges. It keeps pre-v3 ciphertext unchanged but never guesses its original subject. Legitimate recovery of ambiguous older records needs separately audited ownership proof and a scoped re-encryption migration. New subject-scoped messages survive unlinking and subsequent verification by that same subject. Never roll back to an older shared-chat reader on v3.
* Use a trusted migration owner with schema, function and trigger privileges on the named tables. Confirm its authority to see the required workspace and assignment rows under RLS. The authorization invalidation functions have fixed empty search paths and no public/client execution grants. The generation function uses invoker privileges. Validate all trigger owners, target tables, advisory lock availability and Auth lifecycle operations on an isolated managed clone before enabling. Audit any existing policies and grants. No production privileges are granted by these tests.
* The existing trusted application role needs schema usage, the existing resolver's SELECT rights, SELECT on auth.users(id, email_confirmed_at, deleted_at, banned_until), private link SELECT/INSERT/UPDATE under effective RLS, and existing encrypted memory and rate-bucket rights. Do not grant UPDATE on Auth or RBAC, loosen client policies or grant BYPASSRLS to satisfy this change. A role without permitted link visibility fails closed. The isolated fixture does not certify the hosted application role, RLS on the full memory schema or Auth service trigger privileges.
* Private-row locks serialize committed revocations with final writes. An overlapping lifecycle update can wait for that short transaction. A committed change during inference invalidates the result. Neither provider input already sent nor messages already handed to external transport can be recalled. Authorization and network delivery cannot be made one atomic operation. A simultaneous losing writer may need to refresh and retry. Concurrent identical requests may use provider capacity before deduplication at persistence. Changes affecting many links can cause lock waits and require staging load tests.
* Connection status reflects the most recent authorized fetch. Manual refresh and /history remain the synchronization mechanism. Tests use synthetic identities, PostgreSQL 16 and mocked inference. No real Telegram, hosted Supabase or live NVIDIA result is claimed.
