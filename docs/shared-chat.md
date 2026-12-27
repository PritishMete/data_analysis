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

* main.py and firebase_authz/middleware.py register and protect memory_engine/shared_chat.py. It derives the scope from verified identity, checks current membership and analysis.run and serializes writes using PostgreSQL locks. telegram_private.py dispatches existing private bot messages. telegram_nvidia.py supplies the same guarded completion client. A request holds the scope lock through inference. Load-test pool capacity before expanding access.
* migrations/optional/shared_chat_v1.sql adds private.chat_links with RLS and no client grants. One unique Telegram binding, one outstanding five-minute challenge per scope. The signed-in user starts pairing, sends /link with the challenge privately and returns the proof to Flutter. Unlink from either side. All retained shared threads are available to a linked chat. Unlink removes access but cannot erase delivered Telegram messages.
* The existing conversation_memory table holds AES-GCM encrypted state, including up to 100 messages across threads per user/workspace and 200 recent request identifiers. The NVIDIA prompt may use fewer messages under its character budget. New starts another thread, reset clears only the selected one. /switch selects retained threads. /history retrieves web exchanges. Refresh in Flutter to see Telegram replies.
* Flutter analysis/shared_chat.dart is an opt-in tab in ai_analytics_workspace.dart. Only explicitly typed ordinary chat goes to inference. Keep private data out of typed prompts. dashboard/data_screen.dart and analysis/private_recall.dart handle dataset dimensions and local follow-ups separately.

After review and explicit release approval only:

1. Test on isolated staging with existing memory migrations, privileged backend access to private schema and auth.users, existing INSIGHTFLOW_MEMORY_KEY, Telegram pairing settings and NVIDIA settings. Verify the migration runner target. For the separately approved production run use INSIGHTFLOW_ENV=production and python tools/run_authz_migrations.py --shared-chat-only --confirm-production.
2. Coordinate merge with the existing automatic Lambda image workflow. Keep the webhook unchanged. Verify the new digest and health before enabling INSIGHTFLOW_SHARED_CHAT=1 with TELEGRAM_NVIDIA_CHAT=1. Rebuild the existing Flutter web release with its normal defines plus --dart-define=INSIGHTFLOW_SHARED_CHAT=true.
3. Verify pairing, a synthetic web marker via /history, Telegram /ask follow-up and web refresh, /reset, unlink, denied replay and a second account. Separately open the managed Myntra dataset in Ask Data and check dimensions and previous question. Never copy dataset contents into shared chat.
4. Roll back by disabling the server flag, restoring the previous Pages build and Lambda image digest recorded before rollout. Retain the private table and encrypted state. Do not drop data or change the webhook.
