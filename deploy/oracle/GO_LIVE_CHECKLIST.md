# InsightFlow Oracle Go-Live Checklist

This checklist governs the migration of the main InsightFlow website backend from
Render to Oracle. It is a release gate, not authorization to deploy or change
production infrastructure.

## Target request path

`Cloudflare Pages` (Flutter web) -> `insightflow-api` Cloudflare Worker ->
Cloudflare Tunnel / VPC Network -> Oracle VM FastAPI -> Supabase.

Render must not be in the normal production request path after cutover. Keep
the existing Render service available as a rollback option until the owner
separately approves its retirement.

## Gate 0: Candidate integrity

- [ ] Confirm the reviewed candidate branch and exact commit SHA.
- [ ] Confirm PR #159 targets `main`, is not merged, and `main` has not moved
      unexpectedly.
- [ ] All required GitHub Actions checks for the exact candidate SHA pass.
- [ ] Review the complete PR diff, including authentication, authorization,
      upload/download, deployment workflow, and secret/configuration changes.
- [ ] No production database migration, schema change, or secret rotation is
      included without a separately approved change plan.

## Gate 1: Cloudflare candidate preview

- [ ] Owner approves the narrow candidate-only build-trigger correction.
- [ ] Re-read the current trigger settings before changing anything.
- [ ] Change only the build command to copy
      `deploy/cloudflare/insightflow-api.js` to `insightflow-api.js`, then copy
      `deploy/cloudflare/wrangler.toml` to `wrangler.toml`.
- [ ] Preserve the existing candidate branch filter, path filter, preview
      behavior, VPC binding, tunnel ID, and all unrelated settings.
- [ ] Run a candidate preview only. Do not run `wrangler deploy`.
- [ ] Verify the preview is associated with the exact candidate SHA and the
      expected Worker entry point.

## Gate 2: Oracle and private network

- [ ] Owner confirms Oracle account billing and Always Free eligibility in the
      Oracle console. Do not infer eligibility from the VM shape.
- [ ] Verify the intended Oracle VM identity and current private network
      address/hostname.
- [ ] Verify the Cloudflare Tunnel is connected to that intended VM/network.
- [ ] Verify the VPC Network route maps the Worker destination host and port to
      the Oracle FastAPI service. The current `127.0.0.1:8000` target is not
      accepted until the actual tunnel route proves it reaches that service.
- [ ] Verify Uvicorn listens only on loopback and port 8000 is not publicly
      exposed.
- [ ] Verify the HTTPS reverse proxy, certificate, and hostname.
- [ ] Verify local VM health and tunnel/VPC health separately.

## Gate 3: Controlled live acceptance

Run only in an owner-approved verification window, using a disposable test
account and disposable dataset. Do not use real customer data.

- [ ] HTTPS health request returns the expected service/build identity.
- [ ] Unauthenticated protected request is rejected.
- [ ] Authenticated sign-in/session forwarding works without exposing tokens.
- [ ] Tenant, workspace, dataset, and resource authorization deny cross-tenant
      access.
- [ ] CORS permits the exact Pages origin and rejects unapproved origins.
- [ ] Small and boundary-size upload tests pass.
- [ ] Download returns complete content with correct headers.
- [ ] Multi-chunk upload and streamed response complete without truncation.
- [ ] Cancellation/disconnect and retry behavior are safe.
- [ ] Normal analysis request completes against Oracle.
- [ ] Logs contain no credentials, access tokens, or sensitive dataset content.
- [ ] Repeat critical checks through the public Worker URL, not only against
      localhost on the VM.

Record timestamps, exact commit/build identity, test account type, request
IDs, results, and sanitized evidence. Do not store secrets or personal data in
the evidence.

## Gate 4: Production cutover approval

- [ ] Owner explicitly approves merging PR #159 after reviewing final checks.
- [ ] Owner explicitly approves the production Worker release and Pages source
      publication plan.
- [ ] Confirm the production Worker is configured for the verified Oracle route.
- [ ] Confirm the production Pages build will embed
      `https://insightflow-api.jaiphotoshoot.workers.dev`.
- [ ] Keep Render running and unchanged as rollback until the post-cutover
      observation period is complete.
- [ ] No production cutover occurs from a PR preview or draft branch.

## Gate 5: Post-cutover verification and rollback

- [ ] Verify the production Pages build identity and public site load.
- [ ] Verify browser network requests use the Worker API origin and do not call
      the Render backend.
- [ ] Re-run authentication, authorization, CORS, upload, download, streaming,
      and analysis smoke tests against production using disposable data.
- [ ] Monitor Oracle service health, reverse-proxy logs, Worker errors, and
      application errors.
- [ ] If any critical check fails, stop rollout and execute the separately
      approved rollback plan. Do not change database schema as part of an
      application rollback.
- [ ] Record the final production commit, Worker version, Pages build identity,
      acceptance results, and rollback target.

## Current known blockers

- Cloudflare candidate build trigger still has the incorrect entry-point copy
  command; external correction requires owner approval.
- Candidate Worker preview has not yet been verified.
- The VPC destination route to Oracle is unverified.
- Oracle billing / Always Free status is unknown.
- Owner-approved live authenticated API, authorization, CORS, upload, download,
  streaming, and analysis checks remain outstanding.

A repository test, dry run, or local VM health check does not prove that the
public Cloudflare-to-Oracle production path is live. Mark a gate complete only
with evidence from the exact environment and commit being released.
