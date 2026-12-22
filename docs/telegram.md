# Personal Telegram analyst

This opt-in integration receives direct messages in the existing Lambda.
Only send files you have permission to share with Telegram. The bot can
analyze a UTF-8 CSV or the first worksheet of an XLSX file. Send it with a
question in the caption, or reply directly to your own file. A file alone
returns a summary. For example, ask “What are the total sales by region?”

## Privacy and limits

Send `/expenses` or `/start` in the owner chat to get the **Open my expenses**
button. It opens [the website](https://insightflow-3e8.pages.dev/?personal=expenses).
Sign in and request a code in the browser. Keep codes and records out of chat.
The bot never receives the sheet or its access key.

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
