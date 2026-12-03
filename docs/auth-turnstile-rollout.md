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
