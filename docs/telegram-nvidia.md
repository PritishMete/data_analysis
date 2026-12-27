# Private Telegram chat via NVIDIA NIM

## Routing and privacy

The existing Lambda handler processes POST /webhooks/telegram before Mangum
dispatches other paths to FastAPI. No new server, Oracle VM, DNS, Cloudflare
route, database schema, SDK or webhook is needed. Reuse the existing HTTPS
endpoint. The handler verifies the Telegram secret and sender, restricts
requests to private chats, and claims update IDs in api_rate_limit_buckets.
Update IDs are retained for 30 minutes and messages older than 10 minutes
are ignored. The webhook reply requests sendMessage with protected content.
Telegram does not confirm its delivery in that response.

With chat enabled, ordinary eligible text and /ask prompts go to NVIDIA,
including up to 100 prior messages (50 user/reply pairs) encrypted per sender.
The rolling history drops the oldest pair after each additional exchange.
For histories over 8,000 characters the prompt prioritizes the latest
pair, distinct question terms and recent matches in chronological order.
Long conversations may omit some details. Previously discarded turns cannot be recovered.
This is a character budget, not a token guarantee. Maximum prompt length
is 2,000 characters. No personal ledger, file body, prior saved notes or
website history is loaded into the AI prompt. Do not send private information.
The input filter is heuristic. Tell all authorized users about this before
activation. Telegram retains messages under its own policies.

Owner commands, file analysis and finance routes keep their existing behavior.
A number in ordinary text can select expense parsing. Use /ask for general
questions containing numbers. /start and /help explain usage. /status checks
configuration only. /reset clears only the sender's NIM exchanges. Ordinary
owner text can still enter the separate 100-message encrypted note store.
Use /forget_memory after unlocking to clear that store. /ask skips note storage.
Neither reset deletes Telegram chat history or expenses.

NIM context is one encrypted record per sender in public.conversation_memory
(migration 0049), scoped by an HMAC pseudonym, reserved workspace telegram:nim:v1
and intent tg-nim-v1. The key is derived per sender with domain separation
from TELEGRAM_WEBHOOK_SECRET. Preserve this secret. Rotation requires a migration
for old context and the existing pairing. Context persists until reset or
replacement. PostgreSQL transaction advisory locks reject overlapping requests
for the same sender. Each active inference uses a database connection.
Chat has a six-request fixed UTC minute limit per sender even in owner test
mode. The seventh returns a notice, subsequent excess requests are ignored.
The legacy owner daily caps and /lock still apply on their existing paths.

## Configuration

Keep secrets in the existing Lambda environment or approved secret injection
process. Never put values in Git, command arguments, logs, screenshots, or
support messages. Avoid verbose HTTP logging.

| Variable | Use |
| --- | --- |
| TELEGRAM_NVIDIA_CHAT | Off by default. Set to 1 only after approval. |
| TELEGRAM_OWNER_ID | Existing numeric private owner ID. Required. |
| TELEGRAM_CHAT_ALLOWLIST | Optional comma-separated additional numeric IDs. Leave blank for owner only. Guests get AI chat only. |
| TELEGRAM_BOT_TOKEN | Existing BotFather token. Use the same bot for typing and webhook administration. |
| TELEGRAM_WEBHOOK_SECRET | Existing 32–256 character secret using letters, digits, underscores and hyphens. Must match Telegram. |
| NVIDIA_API_KEY | Existing NVIDIA NIM bearer credential. |
| NVIDIA_BASE_URL | Keep existing configuration. Only https://integrate.api.nvidia.com/v1 with optional trailing slash is accepted. |
| NVIDIA_MODEL | Preserve the deployed model. Repository fallback is nvidia/nemotron-3.5-lightning-30b-a3b. |
| DATABASE_URL | Existing PostgreSQL connection with access to the rate and conversation tables. |
| TELEGRAM_WEBHOOK_URL | Operator tool only. Verified HTTPS URL ending in /webhooks/telegram, without credentials or query parameters. |

The shared NVIDIA client sends OpenAI-compatible messages to POST
/chat/completions. It never contacts OpenAI. There is no model fallback.
Existing service quotas still apply. Rate limits cannot guarantee zero cost.

## Verification and release

1. From the repository root with Python 3.12 and existing dependencies installed,
   run the following PowerShell command. Calls to Telegram and NVIDIA are mocked.

       python -c "import glob, os, pytest; os.environ.update(INSIGHTFLOW_ENV='test', INSIGHTFLOW_AUTH_REQUIRED='false'); raise SystemExit(pytest.main(['-q', *glob.glob('tests/test_telegram*.py'), 'tests/test_nvidia_nim.py', 'tests/test_lambda_handler.py', 'tests/test_private_recall.py']))"

   These CI test settings apply only to the child process. Run with synthetic
   credentials and a local test database, never in the deployed environment.

   The optional concurrency test requires TELEGRAM_TEST_POSTGRES_URL pointing
   to a new empty disposable PostgreSQL database at postgresql+psycopg://localhost:PORT/DB.
   It creates a fixture table. Never use a shared or production database.
2. After approval, review the feature PR and wait for all required checks.
   Verify the account ending 5313, region ap-southeast-2, function
   insightflow-backend, migrations 0049 and existing Telegram setup. Record
   the current image digest and configuration for rollback. Check available
   quotas and allow enough Lambda execution time for the 15-second generation
   deadline plus database and network overhead.
3. Only after deployment approval, merge into main. The existing
   .github/workflows/deploy-lambda.yml builds linux/amd64, pushes to ECR,
   publishes the image tagged with the merge SHA, and checks /health.
   Verify the deployed digest against that tag and check the public response.

       aws lambda get-function --function-name insightflow-backend --region ap-southeast-2 --query '[Configuration.State,Configuration.LastUpdateStatus,Code.ResolvedImageUri]'
       curl.exe --fail https://insightflow-api.jaiphotoshoot.workers.dev/health

4. After activation approval, edit only TELEGRAM_NVIDIA_CHAT in the existing
   Lambda environment to 1. Retain all other variables. Keep the guest list
   empty unless separately authorized. No webhook change for this existing bot.
5. In a private chat try /start, /help, /status, then /ask Invent a name for a
   blue bicycle and /ask What name did you suggest? Verify /reset removes
   that context. Confirm an unauthorized test account receives no response.
   A live request consumes NVIDIA and AWS usage.

## Webhook administration (separate approval required)

Only for a new or deliberately changed endpoint, verify the destination is
controlled by you. Registration replaces the current webhook and sends the
shared secret to that destination on future updates. Inject operator variables
securely into the environment, then from repository root run

    python -m tools.telegram_webhook register --confirm

To disconnect the entire bot including finance and files, only if explicitly
approved, run

    python -m tools.telegram_webhook remove --confirm

Both actions preserve pending updates. Old updates can still expire. Do not
paste a bot token into browser URLs. See https://core.telegram.org/bots/api#setwebhook.

## Rollback and troubleshooting

Disable chat by restoring TELEGRAM_NVIDIA_CHAT to its previous value or
removing it. Do not remove the webhook. If code rollback is approved, restore
the prior immutable ECR image on the same function, wait for update success,
verify /health and retest /start. No schema rollback is needed.

- No reply — check sender ID, direct chat, update age, webhook secret, duplicate
  updates, rate limits, and Lambda logs without logging request bodies.
- Upload instructions — verify feature flag, deployed image, and message type.
- Unavailable — verify NVIDIA key, approved endpoint, model access, database
  permissions and quota. /status does not authenticate against NVIDIA.
- Busy or timeout — wait for the previous request to finish and send a new
  message. No automatic retries of inference. Typing is best effort.
- Truncated reply — ask for a shorter answer. Output is capped at 700 model
  tokens. Incomplete model responses are rejected and oversized complete text
  is shortened with a visible notice.
