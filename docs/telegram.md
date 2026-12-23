# Personal Telegram analyst

This opt-in integration receives direct messages in the existing Lambda.
Only send files you have permission to share with Telegram. The bot can
analyze a UTF-8 CSV or the first worksheet of an XLSX file. Send it with a
question in the caption, or reply directly to your own file. A file alone
returns a summary. For example, ask “What are the total sales by region?”

## Privacy and limits

Send /expenses or /start in your private bot chat. Choose **Open private
expenses** for the Telegram Mini App, or **Open website** for the separate
browser sign-in. Use a current Telegram client with Mini App 8.0 support.
Do not post codes, balances, PINs, card details or notes in chat.

## Private Slice ledger

Tap **Email me a code**. Switch to your inbox before unlocking, then enter
the code in the same panel within five minutes. Use **Balance** or enter a
note and tap **Review**. Choose **Save entries** or **Discard**. For example,

    December 2-10
    Opening balance 500
    +25.75 interest
    -80 lunch
    From personal fund 10+10
    Total 465.75

Check the dates, signs and calculated balance before saving. A new preview replaces the
previous one. Entries appear on the website after refreshing the relevant
month. A total is a check only. The bot flags differences without rounding.
Opening balances only work for an empty Slice ledger. A date range uses
its first day and retains the range in the description. For exact dates
put YYYY-MM-DD on its own line. Undated notes use India time. Use explicit
signs to avoid ambiguity. Unsigned interest, salary, refunds, amounts from
someone and descriptions ending in “payment” default to credits. Other
unsigned items default to spending. Send up to 15 entries per note.

The server verifies Telegram-signed launch data and the configured owner
before sending email. A fresh launch is required after five minutes to
request another code. The code is bound to that panel's challenge. The
verified panel holds a separate random grant in memory. The database stores
only a digest in the existing code_hash field. A positive grant_expires
distinguishes this state from a pending code. Old chat sessions cannot
access the panel. Neither the bot nor the panel can transfer money.

Visible, online panels renew the five-minute grant. Telegram deactivation,
a hidden or frozen page, closing or going offline clear unlocked data
and request revocation. Moving keyboard focus while Telegram still reports
an active, visible panel leaves the session open. If a disconnect or app exit prevents
delivery, the last grant expires server-side after five minutes. The next
operation clears an expired draft. Use **Lock now** or send /lock in chat
to revoke access immediately. The chat can no longer verify codes or read
or write the ledger. Existing chat messages remain in Telegram.

Panel commands use the existing daily limit. Email has separate hourly
and resend limits. The button shows a countdown based on the server's
60-second resend interval and five sends per hour. Verification stays
available during a resend wait. Renewals and panel locking do not consume the daily
limit. The deterministic parser never sends panel notes to the AI model.
Test with node --test apps/flutter_app/test/telegram_expenses_test.cjs and
python -m pytest tests/test_telegram_expenses.py tests/test_telegram_private.py.

### Pairing and rollback

Run the repository migration tool with --inspect first. After approval,
use --telegram-expenses-only --confirm-production with the existing
production database, the private bot owner and webhook secret, and the
verified account email supplied as TELEGRAM_EXPENSE_EMAIL to the migration
process only. The runner pairs a single existing user. It refuses to
re-pair automatically. Changing the email, bot owner or webhook secret
invalidates access. Deploy the matching Lambda and web builds. To roll
back, restore the prior builds and retain user records.

## Document limits

* The Lambda entry point authenticates Telegram's secret header before
  parsing the event and requires the exact owner ID in both sender and
  private chat. Forwarded, group, bot and stale messages are ignored.
* This feature is independent of website uploads. It reads only a direct
  attachment or the owner's original attachment in a reply. It cannot
  select workspaces, query existing stored files or grant permissions.
* Documents are downloaded into memory from Telegram over HTTPS. No
  forwarding to cloud object storage. Telegram can retain chat contents.
  The existing AI planner receives the sanitized question and masked
  column labels only. Values typed in the question may reach the model.
  Strict field masking must remain active. DuckDB processes rows in memory.
* The application accepts up to 5 MiB, 128 columns, 100,000 rows and 500,000
  cells. Use headers, consistent row widths and plain values. Workbook
  formulas are not recalculated. Grouped answers show at most ten groups.
* Ten unique owner messages per UTC day, including help, as a test limit.
  Existing database rate buckets track daily usage and keyed update digests
  for duplicate suppression. A message counts once even if file retrieval
  needs a retry. This limit does not cap infrastructure costs.

## Starting and troubleshooting

In an embedded browser, select **Open in Web** on the Telegram landing
page. **Start Bot** requests a native app. In the private web chat, press
**Start** or send `/start` for instructions.

Each metadata lookup and file download can retry twice on transient network
errors, interrupted file transfers or temporary server errors. Requests use
an 18-second shared retry window and respect short server delays. A long
rate limit, certificate failure, invalid file or access error stops the
operation. Retries never replay the AI request or send extra replies.
After a final download error, reply to the original file when ready.

Lambda logs report failed transfer stages, attempt numbers, error categories
and retry decisions. Never log URLs, tokens, file names, IDs, content or
raw network exceptions.

## Configuration

1. Create a dedicated bot via the official BotFather and disable group joins.
   Verify ownership with a one-time random pairing challenge in the owner's
   private conversation. Never trust whichever user contacts the bot first.
2. After the reviewed Lambda image is deployed, use private configuration
   for `TELEGRAM_OWNER_ID` (numeric Telegram user ID), `TELEGRAM_BOT_TOKEN`,
   `TELEGRAM_WEBHOOK_SECRET` (at least 32 random URL-safe characters), and
   `TELEGRAM_ALLOW_FILES=1` for explicitly authorized personal files.
   Keep credentials out of commands, tickets, URLs in logs and source control.
   Missing owner or verification secret disables the endpoint. Do not
   change the main application privacy or authentication flags.
3. Register the Lambda function URL plus `/webhooks/telegram` using
   [setWebhook](https://core.telegram.org/bots/api#setwebhook) with the same
   secret_token, message updates only and one connection. Confirm with
   getWebhookInfo. Replies use the webhook response, which does not confirm
   delivery. Verify a real reply with a non-sensitive sample file.
4. To turn off the integration, unregister the webhook and remove only the
   Telegram variables. Revoke credentials in BotFather if compromised.

Run `python -m pytest -q tests/test_telegram_private.py tests/test_lambda_handler.py`
in an isolated test environment. Live traffic and credentials are unnecessary.
