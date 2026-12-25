# InsightFlow Project Memory

## Current verified state

### Telegram command menu and topic picker

/help shows commands and /topics lists the verified account's private
shortcuts, separate from its pending preview. A choice updates only
the encrypted draft. A mixed purchase with distinct suggested topics
requires a choice before confirmation or export. No migration or new
permissions. Rollback target is the automatic suggestions release (e7f9714).

### Automatic private purchase topics

The paired Telegram chat suggests topics for individual unlabelled purchases
after verification. Only the paired owner's confirmed purchases and topics
augment the local example set. /use Name can revise the encrypted preview.
Only the latest /save reference can commit it. /use alone resumes automatic
suggestions after explicit selection. No schema, account or service change.
Rollback target is the private topic shortcuts release (2aefa536).

### Private topic shortcuts

My Expenses lists only a user's own topic names and existing ledgers.
The paired chat accepts names ending in Expense or /use Name. /ledgers
shows private shortcuts, including topics with no entries. The optional
expense_topics_v1 migration follows expense_ledgers_v1. No global bot
commands or new Telegram identities are registered.

### Named personal ledgers

My Expenses filters monthly rows and CSV by ledger. The paired chat uses
/ledgers, /use Name and named statement requests. Previews, openings and
exports belong to one ledger. See docs/personal-expenses.md for the optional
expense_ledgers_v1 migration. Telegram test access requires separate opt-in
and a fresh code. It ends with the website test, never on a sliding deadline.

### Telegram ledger review

The owner-only chat supports deterministic spoken expense summaries, a
pre-save table and read-only /ledger, /sheet, /pdf and /image exports.
Debits, credits, running balances and daily closes are shared across these views.
The opening is carried forward once. Links are requested on demand after saving.
Private chat meters 30 daily expense messages separately from the 10 daily
file analysis and help messages. Both use one update deduplication check.
Manual lock remains available and OTP protections are unchanged.
The five-minute single-use sheet requires a separate email code and an
unchanged active chat view. The shared email budget and existing rate-limit
table bound requests. The website ledger, payment behavior and schema
are unchanged. See docs/telegram.md for scope and limitations.

### Personal expenses

The website's Open sheet action accepts a server-issued test session only
for a configured verified account within a fixed 24-hour window. It cannot
renew as a regular grant. The normal email path stays enabled by default.
See docs/personal-expenses.md for scope and revocation.

The website uses the signed-in Supabase user's local signup date as the
first available expense day. The month arrows, editor, monthly summaries
and CSV respect this boundary. Historical records and the all-months Slice
balance are preserved. This is a website display and entry rule only.

The expense form advertises variable-length support on every request.
The server chooses 6, 8 or 10 digits with no identical neighbors and sends
the actual length with the challenge. Unversioned clients receive eight
digits. The form and API still handle outstanding nine-digit challenges.

The website includes an account-only INR ledger behind a five-minute email
challenge and a separate renewable five-minute grant. Only a visible, online
sheet renews access. See [expense setup](docs/personal-expenses.md)
for the isolated migration and verification steps. The Telegram bot uses
a separate, owner-only email challenge in chat. The old Mini App cannot
reuse that grant. /lock revokes immediately. Chat has no visibility events,
so a five-minute inactivity deadline controls access. An on-demand AWS
Step Functions timer calls the existing Lambda to clear expired drafts
and notify the owner. See [the private bot guide](docs/telegram.md).
The pre-change Lambda image was fcab59c. The private pairing table,
website and its separate session are unchanged.

### Private Telegram documents

The optional Lambda webhook has its own private sender check and explicit
document switch. It cannot load managed datasets or grant workspace access.
The existing site privacy mode is unchanged. See [Telegram setup](docs/telegram.md)
for transport, account binding, limits and verification.
The bot retries temporary Telegram reads within the original message claim.
Regression tests cover interrupted downloads and duplicate deliveries.
The previously verified backend release before this fix was `719c4f4`.

### Excel connection route

Excel opens /?excel=connect with the completion request in the fragment.
The top-level browser removes the fragment before loading Office scripts.
The same tab can restore its original unexpired request through a reload
or one isolated retry. A missing request stops before sign-in and cannot
open the retired code screen. Successful approval clears the pending
browser record. The workbook still holds the separate claim capability.

### Excel browser session recovery

PR #335 shipped in f023ebded1bb3ca7713875162101cc62f9f9448c.
Pages run 50818099626 passed. The website, browser approval and report
entry pages served this commit. The compiled bundle contains the new
approval flow and the installed Excel pane displayed the new sign-in
screen. Rollback target is 9329b9a03dbe241b119920fcb073ec13d6d6a771.

Excel and the browser confirmation screen use the website authentication
components. The browser verifies the account before offering Connect.
An expired or rejected session can restart sign-in once in the same tab
using the existing isolated retry. The original three-minute deadline
and explicit approval still apply. A temporary account lookup failure
can retry the lookup without approving. Cancel stops the Excel pane from
claiming that attempt. Authentication policies and API routes are unchanged.
Check with the Flutter powerbi_sign_in, powerbi_browser_return and
excel_auth_gate_recovery tests and the Node powerbi_browser_test.cjs suite.

### Excel DataCo delivery calculations

PR #334 shipped in 9329b9a03dbe241b119920fcb073ec13d6d6a771.
Pages run 50814964602 succeeded. The live build stamp and both Excel
analysis scripts matched the tested build. The Excel pane exposed the
account menu and returned to Continue with browser after local sign-out.
Rollback target for Pages is 80ceba63c826c5da1a9ee6588e7dca8e7e57e8fe.
This release involved no database migration or backend deployment.

The complete DataCo schema uses whole elapsed days from order to shipment
minus scheduled days, following the Power BI report. The Excel task pane
reads the scanned range in chunks, projecting the 11 analysis fields for
visible rows. Group rates use order lines. Explicit per-order profit,
loss and late counts use distinct order IDs and sum visible profit per ID
before classification. The shipping-mode risk estimate uses orders placed
before June 24, 2017 and shipped before July 1 for training, and orders from
July 1 for evaluation. It is specific to this historical dataset.

Explicit flag rates still read Late_delivery_risk. Partial extracts retain
the previous flag-based fallback and the existing alerts and backtest
commands. The full schema requires visible analysis columns, valid DataCo
MDY dates or Excel 1900 serials and consistent shipping details within an
order. Run node apps/flutter_app/test/excel_orders_test.js for synthetic
calculations and mocked Office filter checks. A live task pane test remains
separate. The Excel tab row exposes the existing
device-only sign-out through the InsightFlow account menu. Authentication,
authorization and backend policy are unchanged.

### 2026-12-21 — Recovery when a saved browser session is rejected

The browser approval page distinguishes rejected sessions, expired
requests, rate limits and service errors. A rejected saved session offers
one in-tab sign-in with session persistence disabled. The original
three-minute handoff and explicit confirmation still apply. The report
or workbook retains its claim capability. No API or database changes.

### 2026-12-21 — Browser sign-in from the Power BI visual and Excel

The InsightFlow Refresh visual accepts `insightflow:login:` messages from
its report frame and invokes the host launcher. The report sign-in view
uses that bridge and skips embedded credential fields and CAPTCHA.
Excel uses Office's browser launcher. Both show the reference to compare
before choosing Connect in the top-level browser. The website can restore
an existing session for a validated request. The report stays in memory.
The generic request also survives a Google redirect in the same tab.
The web build stamps both entry pages to avoid loading stale sign-in code.

### 2026-12-20 — DataCo local Excel questions

The Excel web engine uses a fitted TF-IDF nearest-neighbor model for eight
topics. Run python tools/train_supply.py to reproduce the browser model
on stdout. Training uses authored questions only. Run
node apps/flutter_app/test/excel_supply_test.js for synthetic evaluation.
With --csv, pipe a pandas split JSON projection (index=False) of the late
flag, shipping mode, order status, order profit, region, department and
order date. DataCo rates use item rows and Late_delivery_risk, which differ
from the report's cleaned KPIs. Section 8 informs the recommendations.
Delivery alerts fit local shipping-mode rates per query. For groups of at
least 50 rows, smooth AM/PM order-time rates toward mode with 50 prior
observations and give recognized payment Type a one-third subgroup weight.
Only order-time information is used. Missing time or type backs off to
coarser rates. Integer serial dates are treated as time unknown. Compare
against mode-only at the same threshold. "Backtest delivery delay alerts
on final day" hides the last date in memory and requires complete labels.
Use a complete DataCo order date, shipping mode and binary outcome, leaving
only future outcomes blank. Validate chronologically on the last ~20% with
a 7-day gap. Alert at 70% with 20+ examples and positive precision lift.
No fitted parameters persist. Dates assume Windows 1900 and DataCo MDY.
Mixed MDY text days >12 plus only ambiguous numeric dates (10+ each) trigger
an in-memory swap with review notice. Fully numeric locale errors cannot
always be inferred. Save as XLSX to retain InsightFlow_QA. Run the synthetic
excel_delivery_test.js and excel_supply_test.js before changing these paths.

- PR #305 shipped local workbook planning. The follow-up routes both filter writers through a single fresh worksheet permission check, preserves the scanned range and creates a separate result. Repeat the synthetic Excel network audit after deployment.

- Power BI Desktop has a dedicated HTTPS entry candidate. Live login verification is pending.

- Last source audit: 2026-11-25.
- Latest implementation audit branch: `codex/fix-auth-regressions`, merged by PR #96.
- Latest main audited: `c1798aa5` (`Merge PR #96`).
- Last verified source commit: `c1798aa5be269c0c9ef2342653c2e449aef72609`.
- Existing documentation branch audited: `codex/security-hardening-deploy`, based on older history and containing the initial six generic docs.
- This documentation work is on a new branch based on latest `origin/main`.
- Current repository evidence includes Flutter Web, Excel bridges, FastAPI routes, Supabase/Firebase authorization, PostgreSQL migrations, Render configuration, GitHub Pages, and multiple CI/security workflows.

## Current status and priorities

- Dataset metadata access and control-table privileges are covered by the 2026-12-07 security change below.

- AI Analyst navigation from the Management Cell includes a top-right return button. See the 2026-12-07 entry below.
- Documentation governance: MERGED on PR #95.
- Authentication regression fixes: DEPLOYED — live user journeys still require authorized manual verification.
- Priority 1: complete live website and Excel Desktop acceptance testing.
- Priority 2: keep implementation, automated, end-to-end, and production verification separate.
- Priority 3: investigate the optional Cloudflare Workers build failure without changing its configuration.
- Current focused bug-fix branch: `codex/fix-excel-and-branch-access`; not merged or deployed.

## Important decisions

- Raw workbook values remain local by default.
- AI output is untrusted and must become a validated structured operation.
- Authentication and authorization are separate boundaries.
- Authorization and database protections are server-side and migration-backed.
- Render and Pages deployments require verified CI and explicit approval.

## Completed in this documentation change

- Added `AGENTS.md`, `security.md`, `testing.md`, and `deployment.md`.
- Replaced generic project drafts with source-backed `PRD.md`, `architecture.md`, `rules.md`, `phases.md`, and `design.md`.
- Added evidence paths, status vocabulary, Mermaid architecture flow, deployment boundaries, and known limitations.

## Known discrepancies and unknowns

- The existing documentation branch is not based on current `main`; its claims require reconciliation before merge.
- Provider secrets, live Render state, live Pages state, and production database contents cannot be verified from source alone.
- The repository contains legacy and current route families; route ownership must be checked per task.
- Some capabilities are implemented but lack one end-to-end acceptance command.
- Phase 2 identity/authorization is implemented and covered by important automated checks, but is not marked fully verified because complete end-to-end and production verification are not established.

## Verification record

- Focused authentication regression contract tests passed locally on 2026-11-25.
- Excel JavaScript bridge tests passed locally on 2026-11-25.
- Backend management/authorization and Excel handoff crypto tests passed locally on 2026-11-25; PostgreSQL-dependent tests were skipped where the disposable database prerequisite was unavailable.
- Live Supabase logs showed invalid refresh-token and refresh-token rate-limit events from the Pages origin; no production configuration or database changes were made.
- Live Excel Desktop and authenticated production user journeys remain unverified.
- Production Supabase logs on 2026-11-25 showed concurrent refresh-token calls from the Pages origin, including HTTP 200 rotations interleaved with `over_request_rate_limit` (429) responses. No tokens or credentials were recorded.
- Render request logs contained no matching Branch Data & Access requests in the inspected window; the failure cannot be claimed as a backend authorization decision without a correlated reproduction.

## Latest CI and deployment status

- Independent administrator portal branch `codex/user-diagnostics-admin-panel` is published in PR #115 at commit `761eb87dda83dc09d27dd56435392d3cead166ee`; the dedicated Admin Portal CI, backend, PostgreSQL security, Excel PostgreSQL, management validation, and security scanning workflows all passed. Cloudflare Pages and Render deployment remain pending provider credentials/configuration and migration approval.
- Security hardening follow-up is pushed at `faa3d89f`; PR checks are pending for organization/branch isolation, anonymous session claiming, rate limits, sanitized exports, and in-memory admin token handling.
- Remaining blocker follow-up is pushed at `b33418a3`; migration 0042 claim hashes are nullable with a state constraint, claim locking is atomic, payloads are allowlisted, the six admin views are wired, and a disposable PostgreSQL diagnostic test is included in Admin Portal CI.

- Latest verified CI result: all required PR #96 and post-merge workflows passed for `c1798aa5be269c0c9ef2342653c2e449aef72609`.
- Latest independently verified Render status: live deployment `dep-dc35do7avr4c73ecb4ag`, service `data_analysis`, commit `c1798aa5be269c0c9ef2342653c2e449aef72609`; `/health` returned 200 with `database_ready: true`.
- Previous Render rollback target: live deployment `dep-dc2g8197lnhs73ecr9l0`, commit `1e9efd0cad94971d4abd0f71a2572f504288dbfa`.
- Latest independently verified GitHub Pages status: post-merge workflow `45537604864` succeeded and the live index contains `c1798aa5be269c0c9ef2342653c2e449aef72609`.
- Live backend build identity: frontend build `8ead2764ba32`; backend commit `c1798aa5be269c0c9ef2342653c2e449aef72609`.
- Never promote these fields to success without provider evidence for a specific commit.

## Decision history

### 2026-12-09 — Oracle upload routing and authenticated telemetry

Live Chrome requests showed Oracle upload reservations rejected with `Resource authorization context required` before the upload service ran. Added the exact reservation and completion POST routes to the existing service-authorization policy. Their handlers retain verified identity, workspace membership, branch/grant and reservation ownership checks. Authenticated diagnostic events now use `/v1/admin/events`; the anonymous `/v1/diagnostics/events` endpoint requires a claim secret and had returned 422 for signed-in events.

Focused backend verification passed 65 tests covering route dispatch, unauthenticated rejection, denied branch access, existing dataset authorization, telemetry contracts and multipart completion. Live deployment and the 90 MB production upload remain pending verification.

### 2026-11-26 — Independent administrator portal

Added the separate `apps/admin_portal` Cloudflare Pages frontend, server-authorized `/v1/admin` diagnostics routes, additive migration `0042_diagnostic_admin.sql`, audit logging, focused contract tests, and branch-scoped CI. No production migration or deployment was performed.

### 2026-11-26 — Diagnostics security hardening

Rejected arbitrary organization expansion, required target organization membership in directory/timeline/export queries, added branch-aware scope enforcement, one-time hashed diagnostic session claims, shared database-backed rate limits, authenticated event ingestion, formula-safe CSV output, and memory-only frontend access tokens. No production infrastructure or database was changed.

### 2026-11-26 — Final admin portal blocker fixes

Made `claim_token_hash` nullable while preserving the claim-state check, separated row locking from aggregate identity resolution, added payload allowlisting/redaction and disposable PostgreSQL coverage, and completed the advertised admin sections without persisting access tokens. No production changes were made.

### 2026-11-25 — Isolated authentication regression fixes

Cleared locally rejected refresh-token sessions, unwound authenticated navigation after successful logout, and cleared stale Excel task-pane sessions before opening a new handoff dialog. Preserved token, origin, expiry, and authorization checks. The changes require review and CI before any deployment.

### 2026-11-25 — Investigated remaining Excel and Branch access failures

The reported Excel dialog failure is consistent with refresh-token contention: `refreshAuthenticatedUser()` called `refreshSession()` directly while Supabase automatic refresh and task-pane/dialog contexts could rotate the same session concurrently. The focused fix routes authoritative user verification through the shared session coordinator and adds sanitized operation/correlation diagnostics. Branch Data & Access now rebuilds its bearer headers from the coordinated session and re-resolves a missing workspace selector from authoritative `/v1/authz/me` membership data; no permissions or database policy were changed. Live authenticated acceptance remains pending.

### 2026-11-24 — Created project knowledge system

Created ten repository-grounded Markdown documents on a branch from latest `main`. Preserved the existing documentation branch and did not modify application source, migrations, infrastructure, or deployments.

### 2026-11-24 — Tightened verification and agent guidance

Added instruction precedence, nested-file discovery, compatibility pointers, feature-level phase status, design-token ownership, current-priority tracking, and explicit unverified CI/deployment fields.

## Maintenance protocol

After meaningful implementation, merge, architecture decision, or deployment, update the relevant current-state section and append one concise dated decision entry. Do not add secrets, credentials, or raw user data.


### 2026-11-27 — Correct historical customer backend request metrics

The company-wide overview and Backend Request Logs previously queried
`platform_backend_events` without applying the customer-route policy. That allowed
historical admin-console/control-plane requests recorded before the middleware
exclusion to remain in the displayed customer request total. The fix applies one
shared SQL route predicate to the request total, error total, and request-log list;
the customer diagnostic event ingestion route remains included. Existing records are
preserved. No production database writes, migrations, Oracle VM changes, or main-site
frontend changes are part of this fix. At implementation time, the PR and Render
deployment are pending validation.

### 2026-12-03 — Keep legacy Excel validation out of production publishing

A source audit found that the legacy Excel workflow could publish to the shared `gh-pages` branch without the CAPTCHA build flags used by the canonical main publisher. Converted that workflow in the current candidate to validation-only while preserving its existing Flutter and Excel tests, removed its production environment and write permission, and added publication/credential regression contracts. The canonical main publisher remains unchanged. Historical branch definitions and the production environment branch policy still require verification before activation. No provider credentials, production settings, database, merge, or deployment are changed by this source correction; CI and genuine acceptance must be verified separately.

### 2026-12-07 — Return from AI Analyst to the Management Cell

The analysis route now supplies a back action in place of the floating InsightFlow brand. Returning reveals the existing Management Cell section and uses the route’s normal refresh-state cleanup. Standalone launches omit the return action.

### 2026-12-07 — Scope dataset metadata and restrict control-table privileges

Schema-intelligence reads use the managed original-dataset policy for the requested dataset and any linked dataset disclosed in the response. Migration 0046 revokes and verifies client `TRUNCATE` privileges on the ten audited control tables. The migration is applied through the separate production migration workflow.

### 2026-12-12 - Optional Oracle notification email opt-out

Added a signed, account-scoped unsubscribe confirmation and a private opt-out table. Existing-account invitation notifications honor opt-outs and include the link. Production requires the reviewed migration, Lambda unsubscribe settings, and a live smoke test.

### 2026-12-14 - Power BI Desktop HTTPS entry

Serve the Flutter app at /powerbi for the Desktop report so the CAPTCHA widget can load on HTTPS. Require the expected Desktop ancestor and an opaque sandbox. Session state stays in memory. The startup message contains no report data or credentials. Email links still open outside the visual. The previous Pages release was f9760c4d2d90a8cc51c5cda50ba3589e154f1ace.

### 2026-12-15 - Local analytical queries

Uploaded files skip Office Q&A writes. The local engine filters before ranking
and grouping, supports explicit sums of two multiplied columns, and compares
numeric columns locally. NIM plans retain flat OR logic. Mixed AND/OR requires
clarification. Usage metrics depend on counts returned by the provider.

### Managed analysis and Boolean filters
The managed smart query route evaluates explicit grouped summaries, distinct counts,
top-N, and row comparisons with a bounded parser before general planning. Parentheses
override AND-before-OR precedence. Values are bound in DuckDB against authorized data.
Unresolved WHERE disjunctions request clarification. Managed chat skips Excel export.
A working-copy decision is reusable only within the same request for a matching
workspace, copy and analysis action. The server pins the source version. Lambda
releases pooled connections before freeze in this release. Managed timing logs contain durations only.

### Managed query latency follow-up

The follow-up uses a 64 MiB, 120-second process cache of immutable version frames,
keyed by organization/workspace/dataset/version. Every lookup follows current
authorization and READY version checks; callers receive independent frames.
Warm Lambda connections now use checkout pre-ping and 60-second recycling;
uncaught invocation failures dispose idle connections. This supersedes the previous
per-invocation disposal to avoid repeated TLS setup, without caching permissions.
DuckDB analysis uses two threads. Disabled learning skips unnecessary profiling.
The NVIDIA planner instructions specify overall-average filters and entity-plus-
partition grouping for within-group ranking; actual router calls are counted.
Live pre-change complex tests found an average-reference SQL error (15.387s),
incorrect partition ranking (12.082s), and multi-metric output (16.688s).
The five-second goal requires post-deployment measurements; no guarantee is claimed.

### 2026-12-17 — Local workbook privacy

Removed outbound planning for local commands and filters. Keep literal values in
the task pane, block model submissions including loopback, and use a fixed list
of exchange rates independent of worksheet values. The managed server query
route is separate. Do not infer live traffic behavior from mock HTTP tests.

## Power BI Desktop authentication
The sandbox cannot reliably run CAPTCHA and the API rejected opaque preflights.
Start the browser connection from the visual so a live request exists.
Confirm only when the reference matches. The encrypted, single-use handoff
expires after 180 seconds. Google redirects must return to the same tab.
Email links require a permitted callback and the original tab context.
The API permits credential-free sandbox CORS only for capability claim and
bearer-authenticated account, invitation and overview reads. Other API calls
remain subject to existing origin restrictions. No report data is imported.
Deploy the backend and web build together. Test both methods in Desktop.

Power BI Desktop release testing reproduced a cross-origin WindowProxy error in Dart equality. Keep frame checks in the HTML entry points and read only primitive flags in Flutter.

## Direct Power BI sign-in
The InsightFlow Sign In report restores the shared email/password form in the
sandbox, with per-document sessions and a retry for a failed hCaptcha script
load. The visual must explicitly allow hCaptcha, Supabase and the Lambda host.
If verification fails, browser sign-in is available without transferring a
password. Google starts in a top-level browser and returns via the existing
three-minute, encrypted single-use handoff. Match the reference in the report
and approve in the browser. Never approve a link sent by someone else.
Only the completion capability crosses the host in a URL fragment. The report
keeps the independent claim secret in memory. Browser startup removes the
fragment before loading Office.js and scopes Google return state to that tab.
The API permits JSON handoff creation from credential-free sandbox requests.
Use the updated visual for browser launch. The older Connect package cannot
handle the launch message. No workspace authorization policy changes.

The first live handoff probe returned 403 after a successful preflight.
Apply the same exact JSON create/claim predicate in origin protection and CORS.
Reject cookies, authorization headers and unrelated writes. Poll every eight
seconds to leave room for creation and approval in the existing rate budget.

Power BI CAPTCHA failures use anonymous diagnostic sessions. Search all
diagnostics by the pbi-captcha reference shown in the report or the
powerbi_captcha category. Only allowlisted failure labels are accepted from
opaque origins. No email, login credentials, raw provider messages or
challenge answers are added. Delivery is best effort and independent of login.

On Power BI Desktop only, password sign-in switches to the existing browser
handoff on hCaptcha challenge-error. The visual clears the password before
opening the prompt. Cancellation, invalid credentials, other providers and
ordinary website or Excel sign-ins do not trigger automatic fallback.
The verified handoff must accept Supabase's 12-character refresh token format.
The server still verifies the original and rotated user identities and only
releases a rotated session to the single-use claim holder.

### Excel scan privacy observability

The Excel task pane shows the secure-local scan policy and blocks scans if the
workspace, local engines, or guarded worksheet authorization are unavailable.
The separate synthetic test observer records metadata only. The repository
request inventory and host verification procedure are in
`docs/excel-privacy-audit.md`. Local automated tests cannot attest deployed
Office traffic. A synthetic Mac Excel audit is pending an approved deployment.

Power BI management startup requires the six authenticated GET requests
following overview in ManagementShell. Keep the exact route list in
core/powerbi_cors.py synchronized with the shell. Existing server role checks
still apply. No management writes or profile detail routes are enabled.

Power BI report chat uses a per-question MessageChannel to query bound fields locally. Only the answer returns to the embedded page. Managed sessions and explicit file sources retain their existing paths. Older visuals time out with upgrade guidance.

### Excel compact privacy and synthetic host diagnostic

The verified Excel pane uses a compact secure-local indicator and a details
dialog. The scan gate is unchanged. A developer gesture runs the standard
scan and a local query only on a fixed synthetic sheet, with a temporary
metadata-only outbound observer. Normal sessions never install the observer.
