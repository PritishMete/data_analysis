# InsightFlow authentication CAPTCHA rollout

**Do not activate this draft until staging validation and provider configuration
are complete.** The default build flag is false so deploying unconfigured code
cannot lock existing users out. A disabled flag is not CAPTCHA protection.

## Supported web flow

- A fresh Cloudflare Turnstile managed widget opens in a modal after valid
  password sign-in, account creation, or the Google sign-in action. The modal
  may solve automatically when Cloudflare considers the visitor low risk.
- Cancelling, failure, timeout or missing configuration stops an enabled
  authentication attempt. Tokens are never persisted or logged.
- Password and signup (also reset/resend flows) pass one token to Supabase Auth.
  Enable the Turnstile provider in Supabase so the Auth server validates it.
- Redirect OAuth has no Supabase captchaToken parameter. Google first submits
  its separate token to the existing rate-limited Render authz router. The
  backend checks Cloudflare Siteverify success, hostname and action, then the
  client starts the unchanged Supabase PKCE flow. No token is redeemed twice.
  This is a server-verified *application initiation gate*, not an assertion
  that direct calls to Supabase's public OAuth authorize endpoint are blocked.
  An OAuth enforcement architecture would require separate review.

## Configure without exposing credentials

1. Create a managed Turnstile widget in Cloudflare for
   `insightflow-3e8.pages.dev`. Use a separate widget/project for testing.
2. In Render service `data_analysis` set the **private**
   `INSIGHTFLOW_TURNSTILE_SECRET_KEY` and the exact allowed hostname(s) in
   `INSIGHTFLOW_TURNSTILE_ALLOWED_HOSTNAMES`. Default: production app host.
   Do not broaden CORS, change production routing, or commit a secret.
3. Set GitHub Actions repository variable
   `INSIGHTFLOW_TURNSTILE_SITE_KEY` to the **public** production site key.
   The production workflow also accepts `INSIGHTFLOW_CAPTCHA_ENABLED=true`.
   Never use Cloudflare's testing credentials in production.
4. In the staging Supabase project's Authentication > Bot and Abuse
   Protection, enable CAPTCHA, select Turnstile, and enter the matching
   secret privately. Verify success, invalid token, cancel, replay, timeout,
   Google OAuth callback, password signup/login, email verification/resend,
   password reset, and the Excel authentication dialog. Review every other
   client of the same Supabase project before enabling project-wide CAPTCHA;
   the non-web bridge fails closed if explicitly enabled, and native clients
   need a compatible provider integration.
5. Coordinate production activation only after staging success. Deploy the
   compatible backend and enabled frontend, confirm real Google validation,
   then enable Supabase's production CAPTCHA enforcement using the matching
   secret and immediately verify all flows. Do not call activation complete
   until both provider-side verification paths have been demonstrated.
   If a provider-side change causes an outage, coordinate restoring the prior
   provider settings and frontend build; do not introduce a client bypass.

References:
- https://supabase.com/docs/guides/auth/auth-captcha
- https://developers.cloudflare.com/turnstile/get-started/
- https://developers.cloudflare.com/turnstile/get-started/server-side-validation/

## Zero-budget automated provider-contract validation (2026-12-03)

The separate GitHub Actions workflow `.github/workflows/captcha-isolated-auth.yml` starts fresh disposable Supabase stacks on standard public-repository hosted runners, using Cloudflare's official deterministic test credentials. It does not link a hosted project, load production secrets, or require a local checkout, paid upgrade, or another hosted Supabase project. The test script rejects non-loopback endpoints, disables redirects and proxies, and logs no credentials. The first three jobs cover provider success, rejection, and the provider's simulated already-spent response with confirmation disabled. A fourth, confirmation-enabled disposable stack captures signup and resend emails via its own Mailpit API, verifies the unconfirmed-login denial and CAPTCHA requirement on resend, redeems the captured local confirmation link without following external redirects, and checks subsequent password login. No actual email is sent to an external mailbox.

These are not full live staging acceptance. Real hosted email delivery/callback, Google account selection/PKCE, Excel and native flows, and production enforcement remain separate gates. A dummy successful Siteverify response uses `example.com` and omits the action, so the Google hostname/action contract still requires a real managed widget. Keep PR #183 draft until real isolated-browser/provider acceptance passes; never deploy dummy keys or alter the existing `test` project.

## Render-based release safeguards

The Oracle migration is deferred. Validate and release the CAPTCHA feature against the current approved Render backend, independently of Oracle PR #159. The production web publisher only runs for main, rejects known dummy Turnstile sitekeys when activation is enabled, and retains the existing Render origin check. The Google verification endpoint rejects dummy provider secrets and returns generic non-cacheable validation errors rather than reflecting malformed request inputs. These checks do not replace real isolated staging acceptance or authorization to activate production protection. Reconcile any later Oracle migration with the CAPTCHA changes before switching backend origins.

## Modal lifecycle and maintained-client review (2026-12-03)

The deterministic JavaScript bridge suite exercises success, cancel/close, late callbacks, expiry, provider timeout, unsupported environments, watchdog timeout, duplicate requests, malformed input, render exceptions, synchronous completion, provider loading/retry, compact widget selection, and focus restoration. It uses a simulated DOM and provider, not an actual browser or real widget. Real visual behavior, provider iframe operation, and interactive user acceptance still require the Codex embedded browser and a real isolated widget.

Source review confirms normal Flutter sign-in/sign-up, company registration Google OAuth, and account-management password reauthentication use the central CAPTCHA-aware Supabase auth service. The Excel sign-in dialog hosts the same sign-in UI and uses the existing PKCE and separate task-pane session handoff; that does not prove Turnstile works inside actual Excel. The non-web bridge deliberately fails closed if enabled. Existing installed native clients and any other client of the production Supabase project must be audited and proven compatible before project-wide enforcement; do not switch on protection merely because web CI passes. This is a scoped source review, not a complete inventory of deployed clients or a real provider test.

## Single production publisher (2026-12-03)

The current source revision reserves `gh-pages` publication for `.github/workflows/flutter-web-pages.yml`, which runs production publication only from `main` and carries the CAPTCHA build flags and validation. The legacy `.github/workflows/excel-addin-deploy.yml` now keeps its existing Flutter and Excel validation steps but has read-only repository permissions, no production environment or secrets, and no build-publication steps. This prevents a manual run of that legacy workflow at the new revision from replacing the enabled frontend with a build that omits CAPTCHA configuration. A regression contract checks both the single publisher and the legacy credential boundary.

Workflow definitions on historical branches are not rewritten by this source change. Before production activation, verify that the `github-pages` environment permits production jobs only from the approved `main` branch, or otherwise retire legacy publishing on any still-active historical branch through a reviewed change. Do not infer this provider setting from the repository tests. Real provider acceptance remains required.

### Isolated staging build

Set `INSIGHTFLOW_STAGING_BUILD=true`, `INSIGHTFLOW_STAGING_APP_ORIGIN`,
`INSIGHTFLOW_BACKEND_URL`, `INSIGHTFLOW_SUPABASE_URL` and the isolated
project's publishable key explicitly. Use the staging app origin for the
Excel task pane and email redirects, and the isolated Auth callback for the
Google test client. Verify backend database identity and key pairing in the
isolated environment; a public hostname check alone cannot prove either.

### PR 183 staging artifact and manual acceptance

The two former automatic Pages preview checks uploaded the source root after
`exit 0`. Both reported success while their root URL returned 404. Production
continues to consume compiled files on `gh-pages`. Keep source-branch previews
disabled. The main ruleset does not require those preview contexts.

The dedicated PR staging workflow builds the exact PR head and verifies the
root, bootstrap, JavaScript bundle and SPA fallback over loopback HTTP. Its
ordinary compile-only run uses reserved invalid origins and creates no release
artifact. For an acceptance artifact, first verify the disposable database
identity, Auth issuer and public key pairing using the isolated provider.
Check the registered Google callback and real SMTP delivery configuration.
Set the four PR183_STAGING variables named in the workflow, then apply the
`build-isolated-staging` PR label. Reapply it for each new accepted SHA.
Use only public client credentials here. Keep SMTP, OAuth, Turnstile and
service-role secrets server-side. The job has no Pages deploy credentials.

Publish only the resulting build/web contents to a nonproduction deployment
for the approved staging app origin. Before testing, GET / and a deep link,
check the source marker and bootstrap/JS bytes against the artifact, then
confirm the actual network destinations and staging database identity.
A separate Pages project needs its own approved origin and widget allowlist.
Never point an unverified bundle at production.

1. With CAPTCHA disabled in a disposable baseline, test navigation, layout,
   dialog opening, and cancel-onboarding. Record these as UI evidence only.
2. Enable managed Turnstile on the staging frontend, isolated Supabase Auth,
   and staging FastAPI with the expected hostname/action. Confirm cancellation,
   expiry, rejection and replay fail closed and a fresh retry succeeds.
3. Use a disposable mailbox for signup, resend, delivered confirmation,
   password login and recovery. Check every link returns to staging.
4. Select a Google test account; confirm PKCE restores the session on the
   staging origin and normal workspace authorization still runs.
5. Sideload the staging Excel manifest in supported Office, verify the pane
   and dialog origins, complete login and confirm handoff after dialog close.
   Check any distributed native clients against the isolated Auth provider.
6. Record UTC time, build SHA, status and final route only. Exclude email,
   tokens, callback codes, secrets and workbook contents. Human-assisted
   results count when the operator records actual outcomes on the verified
   build. Require all applicable clients to pass before production enforcement.

