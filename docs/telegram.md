# Personal Telegram analyst

The paired account retains the last 100 eligible incoming chat messages
encrypted under its account UUID. Use /memory, /memory 100, or ask
“What did I say about colour?” for local keyword recall. Active expense
questions are hidden after lock. Unlock before using /forget_memory to
erase this history. /forget resets the separate short-lived query filters.
Files, authentication commands and bot responses are excluded. Avoid
sending credentials. Rotating the webhook secret requires re-encryption.
Use the manual production migration workflow with telegram_memory_only
and confirmation selected on main before testing.

This opt-in integration receives direct messages in the existing Lambda.
Only send files you have permission to share with Telegram. The bot can
analyze a UTF-8 CSV or the first worksheet of an XLSX file. Send it with a
question in the caption, or reply directly to your own file. A file alone
returns a summary. For example, ask “What are the total sales by region?”

## Privacy and limits

Normal chat access locks after five minutes of inactivity. An explicit
owner test can pause that timer only after a new email verification.
For this to work, INSIGHTFLOW_TELEGRAM_TEST must equal the existing
INSIGHTFLOW_EXPENSE_TEST setting for the paired verified owner.
The chat cannot extend that fixed window. The server rejects further
access at the cutoff and reports expiration on the next request.
Use /lock to end access early. Removing either setting revokes test
access. Sheet links and their separate codes still expire in five minutes.

In the paired private chat, send /expenses and reply with the code sent
to the verified account email. You can also use /verify followed by the
code. Only use a code requested for this bot. Telegram can retain codes,
financial messages and bot replies in chat history. Locking blocks new
access. It does not erase messages, hide previous balances or silence
notification previews. Avoid sharing card details, bank codes or PINs.

## Find commands and topics

Send /help for a grouped command menu and buttons. Send /topics or
“show my categories” after unlocking for your own private topic shortcuts.
The menu lists up to eight topics at a time. Use its page buttons to see
more. It shows the unsaved preview separately from saved topics.
The menu is sent in the paired chat only. Telegram can retain these messages.

For example, “I paid 800 for photography classes” can suggest Photography
Classes and offer Education as an alternative. Selecting an option updates
the preview. Review the new confirmation reference before saving.
For a single amount covering two distinct purchases, such as “I paid 90
for petrol and lunch”, choose a topic for the entire amount or cancel and
send the two amounts separately. The bot waits for a choice before allowing
a save or export. It never estimates either portion.

## Choose a private ledger

After verifying, send a topic name ending in Expense, or use /use followed
by any name. For example, Travel Expense creates /travel and Car Fuel
Expense creates /car_fuel. A topic is visible even before its first entry.
Use /ledgers to see your own shortcuts and balances. A shortcut selects
the topic until you switch or lock. Try /travel -80 bus for a preview.
Send /use alone to return to automatic suggestions.

With no topic selected, send a single purchase like “I spent ₹500 on
petrol today”. The private chat suggests a topic such as Car Fuel and
shows the amount and prospective balance. To change the suggestion,
send /use Work Travel or an existing shortcut. This gives the same purchase
a new confirmation reference and discards the old one. Only /save with
the latest reference creates a suggested topic and posts the purchase.
After saving, automatic suggestions continue. Use /cancel to discard a draft.

The classifier runs in Lambda. It matches words and spelling against up to
160 saved purchases from this account, its private topic names and bundled
examples. It can suggest a new topic from a short description. Ambiguous
matches default to Personal for review. No expense text goes to an external
AI. The amount, date and debit or credit come from the note parser.
Batch notes, stated totals, openings, transfers and income stay together
under the chosen topic or Personal when none is selected.

Names start with a letter and allow up to 24 English letters, digits,
spaces or hyphens. Matching ignores capitalization and repeated spaces.
Colliding shortcuts get a numeric suffix. Reserved commands such as /lock
always keep their behavior. A shortcut works only in this verified account.
The bot does not register topic names in Telegram's public command menu.

Try “Picnic: -80 lunch” for a preview, “show my Bank statement” for saved
Bank rows, or /pdf Picnic for a document. A named request selects that
ledger. Resolve a pending preview with /save and its reference or /cancel
before switching. Use /balance to check the selected ledger or see the list
if none is selected. A preview is separate from the saved balance.

### Save a note

Use /balance or send a note with amounts. Review the preview, then send
the complete /save command with its reference or send /cancel to discard.
For a single item use /expense 80 lunch or /income 500 refund. Example note

    December 2-10
    Opening balance 500
    +25.75 interest
    -80 lunch
    From personal fund 10+10
    Total 465.75

Check the dates, signs and calculated balance before saving. A new preview replaces the
previous one. Entries appear on the website after refreshing the relevant
month. A total is a check only. The bot flags differences without rounding.
Opening balances only work for an empty ledger. A date range uses
its first day and retains the range in the description. For exact dates
put YYYY-MM-DD on its own line. Undated notes use India time. Use explicit
signs to avoid ambiguity. Unsigned interest, salary, refunds, amounts from
someone and descriptions ending in “payment” default to credits. Other
unsigned items default to spending. Send up to 15 entries per note.

### Review and export

When expenses are unlocked, use /ledger for a table, /sheet for a one-use
read-only link, /pdf for a document, or /image for a photo. Plain requests
such as “show me the sheet” also work. Exports show the current unsaved
preview if one exists. Use /cancel to switch back to saved entries in that ledger.
After saving, request /sheet for a fresh link. The bot never emails a
sheet code automatically when saving. Statements separate debits and credits.
The opening amount goes in the balance column only. Transfers in and out
affect the balance but stay separate from income and spending. Each date
with transactions ends with its closing balance. A draft uses the amounts
in the preview and any prior balance shown. This is a personal ledger,
not a bank feed. Long chat tables may condense to daily closes.
Those show the latest 30 rows by date with earlier amounts carried forward.
Same-day saved entries use a stable order, not a bank timestamp. Long labels
are abbreviated in chat and attachments. Use the sheet for full labels.
The PDF and image go directly to the paired chat and can persist after lock.

A spoken note can include an opening correction, income, spending and a
stated total. For example

    Opening balance was 500. I received 100 from Client. Two transactions of 20,
    total 40 for travel. The opening balance was actually 510. Total 570.

Send this as one paragraph. The last opening and total replace earlier
figures. Subtotals must agree with counts. In a list explicitly marked
“all spends”, “other spends” or “personal expenses”, common spend labels
like movie or rent are expenses even with a leading plus separator.
Always review the preview. Spending reduces the net balance. When totals
disagree the comparison with spending added is informational only.
No comparison is booked as income. A second opening is preview-only.

A sheet has a separate email code. Enter it in the sheet, never in chat.
Only the newest link can be used, once, within five minutes of issue.
Five attempts exhaust it. Sheet codes share the five-per-hour email budget
and have a 60-second resend interval. A changed view, lock or expired chat
blocks redemption. GET contains only a form. The fragment is removed
before verification. POST checks both the code and the unchanged ledger.
An opened view clears on hiding, going offline, closing or reaching its
original deadline. A lock cannot retract previously delivered content.
No statement files are uploaded to storage, and no new tables are needed.

The owner-only webhook validates Telegram's secret, chat, sender and
paired account. Email codes expire in five minutes with a maximum of five
attempts. Wait at least 60 seconds between sends. Five sends are allowed
per hour. The bot never uses the website session. Existing Mini App links
are a separate path and cannot use a chat code or grant. Only one Telegram
grant is active at a time. The parser calculates amounts in integer paise. No payments
are made.

Send /lock before leaving the chat for immediate revocation and confirmation.
A normal bot receives no event when someone reads a message, switches chats
or minimizes Telegram. After five minutes without an expense command, the
server rejects the grant even if the notification is delayed. The expiry
task clears any draft and sends one silent, protected message to the paired
owner. Delivery is best effort. A timer that finds a renewed or manually
locked session does nothing. A failed timer start rolls back the operation.
The paired owner has 30 expense messages per UTC day, including unlock,
verification, notes and exports. /lock remains available outside both limits.

### Inactivity timer

After approval deploy deploy/aws/telegram-expiry.yaml with CloudFormation
in the backend region, using stack name insightflow-telegram-expiry and
CAPABILITY_IAM. Deploy the Lambda image after the stack is ready. The
existing execution role can start just that Standard workflow. The workflow
can invoke only the existing backend. Each changed deadline starts a
300-second wait and one deadline check. Execution input contains only a
timestamp. No polling or provisioned concurrency is needed. Test with

    python -m pytest tests/test_telegram_expenses.py tests/test_telegram_private.py
    node --test apps/flutter_app/test/telegram_expenses_test.cjs

Verify a synthetic superseded deadline skips delivery before testing the
owner chat. For rollback restore the previous backend image, let pending
checks drain and retire only the timer stack after approval. No schema,
credential or webhook changes are needed for this upgrade.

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
* File analysis and help share a separate limit of ten messages per UTC day.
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
