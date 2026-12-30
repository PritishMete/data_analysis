# Shared chat audit and release plan

Baseline c90b71d (PRs #435 and #436), before edits.

* lambda_handler.py routes the Telegram webhook to telegram_private.handle ahead of Mangum. The handler checks the webhook secret, private sender, owner/allowlist, age, duplicate update ID and rate bucket. telegram_nvidia.respond uses common/nvidia_nim.chat_completion, an advisory lock, per-sender Fernet and one encrypted public.conversation_memory row (tg-nim-v1). It retains 50 pairs with 8000 historical characters per inference. Finance and explicit notes have separate handlers.
* Flutter AiAnalyticsWorkspace uses ChatConsole and DataScreenState. Ask Data records intents and deliberate notes through private_recall.dart and FastAPI memory_engine/private_chat.py. Migration 0049 trims 100 summaries per principal/workspace and uses RLS. These are not 100 chat messages. query_history.routes._verified_scope and firebase_authz.middleware verify Supabase membership and analysis.run. Do not put Telegram messages in the summary path or copy files into chat.
* Production baseline, Management Cell > Datasets & Access > myntra-dataset v1 > Open AI Analytics. Managed scan 24,324 rows, eight columns. A combined shape question returned rows alone. Previous-question recall preferred an unrelated older note.
* No verified general-chat binding exists. Do not reuse expense pairing or infer identity from names. Keep unlinked history private and start sharing only after explicit two-way proof.

## Proposed paths

    Flutter Shared chat -> authenticated FastAPI ----+
                                                    +-> shared conversation -> existing NVIDIA client
    Telegram private webhook -> verified binding ---+           |
                                                                +-> encrypted PostgreSQL state
    Ask Data -> existing managed/local analysis and separate operation summaries

Use one active thread per verified account and workspace, optimistic conversation IDs, serialized writes, one-time pairing and per-user retention. Telegram pulls website messages via /history. The website refreshes on demand. No background polling or extra infrastructure. Keep the existing standalone Telegram path for unlinked users. Never merge old Telegram history on pairing.

## Implementation and release sequence

* main.py and firebase_authz/middleware.py register and protect memory_engine/shared_chat.py. It derives the scope from verified identity, checks current membership and analysis.run and serializes writes on the private owner row. telegram_private.py dispatches existing private bot messages. telegram_nvidia.py supplies the same guarded completion client. Inference runs outside transactions and a changed revision discards the pending answer. Load-test pool capacity before expanding access.
* migrations/optional/shared_chat_v1.sql adds private.chat_links with RLS and no client grants. One unique Telegram binding, one outstanding five-minute challenge per scope. The signed-in user starts pairing, sends /link with the challenge privately and returns the proof to Flutter. Unlink from either side. All retained shared threads are available to a linked chat. Unlink removes access but cannot erase delivered Telegram messages.
* The existing conversation_memory table holds AES-GCM encrypted state, including up to 100 messages across threads per user/workspace and 200 recent request identifiers. The NVIDIA prompt may use fewer messages under its character budget. New starts another thread, reset clears only the selected one. /switch selects retained threads. /history retrieves web exchanges. Refresh in Flutter to see Telegram replies.
* Flutter analysis/shared_chat.dart is an opt-in tab in ai_analytics_workspace.dart. Only explicitly typed ordinary chat goes to inference. Keep private data out of typed prompts. dashboard/data_screen.dart and analysis/private_recall.dart handle dataset dimensions and local follow-ups separately.

After review and explicit release approval only:

1. Test on isolated staging with existing memory migrations, the dedicated restricted shared-chat connection described below, existing INSIGHTFLOW_MEMORY_KEY, Telegram pairing settings and NVIDIA settings. Verify the migration runner target.
2. Coordinate merge with the existing automatic Lambda image workflow. Keep the webhook unchanged. Verify the new digest and health before enabling INSIGHTFLOW_SHARED_CHAT=1 with TELEGRAM_NVIDIA_CHAT=1. Rebuild the existing Flutter web release with its normal defines plus --dart-define=INSIGHTFLOW_SHARED_CHAT=true.
3. Verify pairing, a synthetic web marker via /history, Telegram /ask follow-up and web refresh, /reset, unlink, denied replay and a second account. Separately open the managed Myntra dataset in Ask Data and check dimensions and previous question. Never copy dataset contents into shared chat.
4. Roll back by disabling the server flag, restoring the previous Pages build and Lambda image digest recorded before rollout. Retain the private table and encrypted state. Do not drop data or change the webhook.

## Identity lifecycle for PR 437

Source branch: feature/shared-telegram-web-ai-chat. Record the approved head at release time.
The website checks the exact verified Supabase subject and workspace before every operation.
The link challenge stores that subject. Confirmation must use the same subject. A matching
principal alone never authorizes Telegram. A replacement identity must disconnect the old
binding, then perform both halves of a new link. Disconnect from Telegram is permitted
even after revocation and returns no conversation data. Existing encrypted messages remain
owned by the exact subject, principal and workspace. Older principal-only ciphertext is quarantined. Manual refresh and /history still apply.

The optional --shared-chat-only runner requires the existing migration history and private
schema. It executes shared_chat_v1, shared_chat_subject_v2 and shared_chat_authority_v3 in order under one transaction
and advisory lock. The SQL files are not standalone repeatable scripts. A recorded v1
installation skips v1 and clears unverifiable legacy pairings and challenges during v2.
No conversation data is migrated. If interrupted, verify history and rerun the same runner.
Do not manually mark migrations applied.

Review trigger permissions on auth.users, identity_bindings, organization_members and
workspaces in isolated staging first. The function has an empty search path and no public
execute grant. Account changes set a durable revocation marker, including after reactivation.
Verify the runtime can call the owner-controlled function without direct table access. See the remediation section of SHARED_CHAT_INDEPENDENT_SECURITY_REVIEW.md for role
and trigger prerequisites. Only short private-row transactions serialize lifecycle changes.
Inference runs outside them. Check account-update latency under load.
Test sign-in, account updates, revocation and deletion with managed Supabase before release.
If a trigger interferes with account management, disable shared chat, restore the prior app,
and use a separately reviewed migration to detach the affected triggers. Invalidate outstanding
bindings before re-enabling. Do not restore code that accepts subject-less shared bindings.

Pre-release rollback reference for the existing standalone bot:
sha256:121443b562ff9ba8a3ce5baabd7bb093ccc054a30be62dbf5d170135ef6e8065
Reconfirm the deployed digest and record the current Pages deployment ID before release.


## Restricted PostgreSQL runtime (v4, opt-in)

1. Start from the intended Supabase Auth and Storage schemas, platform roles and extensions.
   Inspect the platform's [event trigger example](https://supabase.com/docs/guides/database/postgres/event-triggers).
   No numbered InsightFlow migration creates public.rls_auto_enable(). Before 0038 the runner
   requires a security-definer event function with the exact project search path pg_catalog.
   Check the function owner, actual body and enabled event trigger separately. The check verifies
   metadata only. On a clean local stack missing this prerequisite, provision the documented
   public-table RLS event hook under the local migration owner, with the project search path,
   before retrying. Test that a new public table has RLS enabled and roll back the probe.
   Never install a no-op or replace a managed function. Resolve any platform mismatch with
   the staging administrator. 0038 revokes RPC access and requires owner-level control.
2. Use the dedicated migration connection to apply numbered migrations in runner order.
   Confirm the existing rate limiter initialization, private schema, encrypted memory,
   authorization tables, extensions.hmac and the migration history. Use
   python tools/run_authz_migrations.py --shared-chat-only for v1 through v3. v2 clears
   unattributed proofs and v3 invalidates all earlier links. Re-link through both clients.
3. Verify a dedicated insightflow_chat_executor group with NOLOGIN, NOSUPERUSER,
   NOBYPASSRLS and no inherited privileges or unrelated members. Use a separate restricted
   inheriting backend login whose only membership is this group. Run
   python tools/run_authz_migrations.py --chat-runtime-only as migration owner. This installs
   v4 separately from v1-v3 and does not provision secrets or logins. Inspect grants on
   private, including unrelated functions with default PUBLIC execute rights, before enabling.
4. Provision one independent, randomly generated 32-byte signing key through secure parameter
   binding into private.chat_verifier(singleton, signing_key) under the migration owner.
   Configure its hex representation as INSIGHTFLOW_CHAT_SIGNING_KEY only in the trusted
   backend. Set INSIGHTFLOW_CHAT_DATABASE_URL to the separate PostgreSQL SQLAlchemy login
   using psycopg. Keep both out of logs, clients and migration files. Retain the existing
   encryption key separately. Both runtime settings are required for restricted mode.
   Partial configuration fails closed. With neither set the legacy driver remains available
   for compatibility. Do not activate shared chat on a privileged default connection.
5. Verify the restricted session and effective grants, including column grants, role switching
   and default privileges. Reject unexpected access. Only the private dispatcher needs EXECUTE.
   It authenticates transaction-bound requests from the trusted server, validates current
   identity, role and assignment in SQL, locks the owner row, and handles only scoped operations.
   The signing boundary trusts the backend that has already verified the JWT or Telegram sender.
   Keep SQL eligibility checks aligned with authorization_context as policies evolve.
   Existing middleware and standalone bot operations still use their regular connection.
6. On failure keep the feature disabled. Roll back the application with both shared interfaces
   disabled, preserve encrypted rows, migration history and key backups, and investigate with
   the migration owner. Do not remove just the restricted settings on an enabled deployment.
   Committed revocations and discarded challenges cannot safely be reversed.
