# Personal expenses

Open **My expenses** in the account controls or visit [the private sheet](https://insightflow-3e8.pages.dev/?personal=expenses).
Sign in, choose **Open sheet**, and enter the full code from the newest
email in the same tab. Each request on the updated site randomly selects
6, 8 or 10 digits. The email and input counter use the same length. Keep
any leading zero. Adjacent digits always differ. A resend clears the old
input and can change the length. The previous code stops working.
Older tabs receive eight digits. If you have an email from before the
update that does not fit, request a new code in the tab you want to use.
The code lasts five minutes. Verification starts a separate session. The sheet
renews access about every three minutes while visible and online, including
while you type. Keeping it open and visible on an unattended device also keeps it
unlocked. Use **Lock now** when you step away.
A new code replaces the prior unlock. The service allows one email per minute,
five per hour per account and five verification attempts per challenge.

### Temporary owner testing

The extra website code can be suspended for a single verified account for
24 hours. This option is off by default. The signed-in account, live session,
email verification and ownership checks still apply. Anyone with a valid
sign-in to that account can reopen the sheet during the window, including
after **Lock now**. Sign out before leaving a shared device. The sheet shows
the end time in the device's local time. Telegram and temporary links keep
their own verification.

After approval, configure `INSIGHTFLOW_EXPENSE_TEST` in Lambda with
`<unix-start-seconds>:<digest>`. Use the lowercase SHA-256 hex digest
of `<canonical-account-uuid>:<trimmed-lowercase-verified-email>` in UTF-8.
Keep the value out of source control and the browser.
Removing the setting stops test grants on the next server request. Neither
a refresh nor a new grant moves the original deadline. Missing, malformed,
future or expired settings leave the normal verification flow in place.

### Monthly entries

The website calendar starts on your Supabase account creation date in your
device’s local time. In the first month, the sheet shows the signup date,
disables **Previous month** and accepts entries from that day onward.
Earlier entries stay saved and are excluded from the website’s monthly
list, totals and CSV. Each all-months ledger balance still includes
the full saved history. Future budgets and Telegram previews are unchanged.

Use **Add entry** for income or spending. Enter amounts in INR with up to
two decimals. Tap an entry to edit or delete it. Use the month arrows and
**Set budget** for monthly limits. Saving a CSV creates a local copy outside
the unlock protection. This feature records amounts only. Never enter payment
credentials, bank account numbers or card details.

Choose **New topic** to create a private ledger with or without transactions.
Topics belong to the signed-in user. Existing ledger names remain available.
Each topic shows its shortcut for use in a paired chat. Creating a topic
does not pair a Telegram account or give anyone access to the bot.

Use **Topic** to filter monthly entries and the CSV or choose **All ledgers**
for the combined view and monthly budget. **Add entry** uses the selected
ledger, defaulting to Personal in the combined view. Editing a category
does not move a record. The optional [private Telegram bot](telegram.md)
can create custom ledgers, preview entries and save them after confirmation.
Refresh the website after saving in chat. Each balance covers all saved
months. Opening balances and transfers are excluded from monthly income,
spending and budget calculations. Transfers in and out appear separately.

## Access and data

The API verifies the Supabase sign-in, looks up the active session and verified
email, and scopes every operation to the authenticated account. A challenge is
bound to a random nonce returned to the tab. Codes and unlock keys are stored
as digests. Unlock keys stay in memory and are checked on every operation.
Closing the sheet, leaving the page or a browser offline event clears the
temporary grant and requests revocation. Hidden tabs stop renewing. A closed
tab or dropped connection may prevent a revocation request reaching the
server. In that case the grant expires five minutes after the last successful
renewal. An expired grant cannot renew. The main sign-in remains separate.
A tab may remember only the
navigation destination across a sign-in redirect for up to ten minutes.

Private tables in PostgreSQL deny direct Data API access. The trusted backend
and database operators have privileged access. No workspace, model, or
unpaired Telegram identity can retrieve these rows. The paired private bot
can calculate ledger balances and insert confirmed entries only. Account
deletion cascades to the records. The database stores integer paise.
There is a limit of 5,000 entries per calendar month per user.

## Deployment and rollback

After expense_ledgers_v1, inspect the migration history and use the reviewed
runner with `--expense-topics-only --confirm-production` to add the private
topic registry before updating Lambda. The owner and shortcut form a unique
pair. No client grants are added. Roll back to the previous named-ledger
release by keeping the registry in place. Empty topics and shortcuts will
be hidden until the new backend and client are restored.

For an installation with both personal finance and Telegram enabled, inspect
the existing schema history, then run the approved optional migration with
`--expense-ledgers-only --confirm-production` before updating Lambda.
The migration adds two nullable fields and labels the four legacy Slice
categories as Slice. Other existing rows become Personal. Keep these
columns on rollback. The old backend does not understand ledger boundaries,
so pause writes and statement exports until the fixed backend is restored.

After approval, run the repository migration tool with `--inspect` against
the existing Supabase database. Use `--personal-finance-only --confirm-production`
with the production environment to apply only the optional migration.
Check that all three tables have RLS enabled and that client roles have no
schema access. Deploy the Lambda and Flutter web release. Check that an
unauthenticated request fails and a second account cannot access the first.
For rollback restore the previous app builds and keep the tables intact.
Use the existing transactional email provider. No new payment service, API
credentials, scheduled jobs or paid infrastructure are needed.
