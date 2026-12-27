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
