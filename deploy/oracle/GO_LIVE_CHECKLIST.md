# InsightFlow Oracle Go-Live Checklist

This checklist governs migration of the main InsightFlow website backend from
Render to Oracle. It is a release gate, not authorization to deploy or change
production infrastructure.

## Target request path

`Cloudflare Pages` (Flutter web) -> `insightflow-api` Cloudflare Worker ->
Cloudflare Tunnel / VPC Network -> Oracle VM FastAPI -> Supabase.

Render must not be in the normal production request path after cutover. Keep
the existing Render service available as rollback until the owner separately
approves retirement.

## Gate 0: Candidate integrity

- [x] Candidate branch: `codex/v12-integration`; use the live PR #159 head
      SHA as the authoritative current head because documentation refreshes
      advance this branch without changing the reviewed application code.
- [x] PR #159 is open, draft, and unmerged.
- [x] GitHub compare was refreshed during this review and confirmed the
      candidate was 86 commits ahead and 0 behind `main`; main remains at
      `6cc83a251c4ac4d008fcd6b21f2fbfb1a11640c5`.
- [x] Six of seven PR-associated workflows have completed successfully for
      exact current head `dec78703ca3fe03eafd65a083d867cd32c78f6b5`.
- [ ] InsightFlow Backend CI run `46367864353` is still in progress for the
      the reviewed application-code head. Recheck its final conclusion before treating CI as
      complete.
- [x] Security scanning run `46367864279` passed for the reviewed application-code head.
- [x] Management Cell Responsive UI CI run `46367864235` passed for the
      exact current head.
- [x] PostgreSQL dataset security integration, Admin Portal CI, Management
      Cell Validation, and Excel Auth PostgreSQL Integration passed for the
      exact current head.
- [x] Candidate Flutter artifact workflow run `46366011771` passed for
      earlier SHA `5629cafc9212784a93e2a4946b641a1056b252f3`; it is not an
      artifact result for the reviewed application-code head.
- [ ] Review the complete PR diff before merge, especially authentication,
      authorization, upload/download, deployment workflow, and secrets/config.
- [x] No production database migration, schema change, secret rotation, or
      production cutover was reported in the candidate work.

## Gate 1: Cloudflare candidate preview

- [x] Owner-approved candidate-only build-trigger correction is in place.
- [x] Repository candidate config has `preview_urls = true` and an
      `ORACLE_VPC` binding referencing the expected tunnel ID.
- [x] Worker source uses the Oracle VPC binding and enforces the exact Pages
      origin for browser CORS.
- [ ] Cloudflare account configuration still reports Preview Builds disabled;
      no active Preview URL has been verified.
- [ ] A successful `npx wrangler preview` build is not proof of an active
      Preview URL.
- [ ] Owner must explicitly approve enabling Preview Builds and configuring a
      separate, non-production Preview Base configuration.
- [ ] Before enabling Preview, verify its build/deploy commands, environment
      variables, VPC bindings, and network destination. Do not copy production
      secrets or route preview traffic to customer data.
- [ ] Verify an active Preview URL tied to the exact candidate SHA.
- [ ] Test only health and disposable data through that Preview. Never run
      `wrangler deploy` as part of candidate validation.

## Gate 2: Oracle and private network

- [ ] Owner confirms Oracle account billing and Always Free eligibility in the
      Oracle Console. Do not infer eligibility from VM shape or boot volume.
- [ ] Verify intended VM identity, OS, hostname, and current network identity.
      The runbook currently describes Ubuntu; confirm the actual target VM OS
      before using its installation instructions.
- [ ] Verify the Cloudflare Tunnel connector is active on the intended VM.
- [ ] Prove the Worker VPC binding reaches the intended Oracle FastAPI service.
- [ ] Prove the configured `http://127.0.0.1:8000` destination is valid in the
      actual tunnel/VPC execution context. A healthy tunnel connector alone is
      insufficient.
- [ ] Verify Uvicorn listens only on loopback and port 8000 is not publicly
      exposed.
- [ ] Verify HTTPS reverse proxy, certificate, and owner-approved hostname.
- [ ] Record local VM health, reverse-proxy HTTPS health, and Worker-to-Oracle
      health as separate checks.
- [ ] Verify a known-good release and rollback procedure.

## Gate 3: Controlled live acceptance

Run only in an owner-approved verification window, using disposable test
accounts and datasets. Do not use customer credentials or production data.

- [ ] HTTPS health returns expected service/build identity.
- [ ] Unauthenticated protected request is rejected with HTTP 401.
- [ ] Valid authenticated request succeeds with session forwarding intact.
- [ ] Expired, invalid, and revoked tokens are rejected.
- [ ] Cross-user, cross-workspace, and cross-dataset access is denied.
- [ ] CORS permits the exact Pages origin and rejects unapproved origins.
- [ ] Small and boundary-size uploads succeed.
- [ ] Download returns complete content with correct headers/checksum.
- [ ] Chunked upload preserves ordering and complete content.
- [ ] Large streamed download completes with matching byte count/checksum.
- [ ] Interrupted download/cancellation does not report false completion.
- [ ] Authorized analysis request completes against Oracle.
- [ ] Upstream failures return controlled, sanitized errors.
- [ ] Logs contain no credentials, access tokens, or sensitive dataset content.
- [ ] Oracle access logs/request IDs prove requests reached Oracle.
- [ ] Worker, Oracle, and Render evidence proves normal candidate requests do not
      fall back to Render.

Record timestamps, exact commit/build identity, disposable test identity,
request IDs, results, and sanitized evidence. Do not store secrets or personal
data in the evidence.

## Gate 4: Flutter artifact and production cutover approval

- [x] Non-publishing Flutter Web artifact workflow added at
      `.github/workflows/flutter-web-artifact.yml`.
- [x] Artifact workflow run `46366011771` reported PASS for earlier SHA
      `5629cafc9212784a93e2a4946b641a1056b252f3`; it was not triggered for
      reviewed application-code head because the
      intervening checklist updates are outside its path filters.
- [x] Artifact named
      `insightflow-flutter-web-5629cafc9212784a93e2a4946b641a1056b252f3`,
      artifact ID `15352262790`, digest
      `sha256:f552e19a9208b2325ffd84af245e8b23dd140c8255fa7da5360727044cd4460d`.
- [x] Artifact workflow is non-publishing, uses `contents: read`, and checks
      root base href, source SHA, Oracle Worker origin, Render hostname
      exclusion, credential/private-key markers, and uploads the artifact.
- [ ] Artifact uses non-production placeholder configuration. It proves build
      structure and static routing safeguards only, not live auth or Oracle
      connectivity.
- [ ] Owner explicitly approves merging PR #159 after reviewing the final diff.
- [ ] Owner explicitly approves the production Worker release and Pages
      publication plan as separate actions.
- [ ] Confirm the production Worker is configured for the verified Oracle route.
- [ ] Keep Render running and unchanged as rollback until the post-cutover
      observation period is complete.
- [ ] No production cutover occurs from a PR preview or draft branch.

## Gate 5: Post-cutover verification and rollback

- [ ] Verify production Pages build identity and public site load.
- [ ] Verify browser network requests use the Worker API origin and do not call
      Render.
- [ ] Re-run authentication, authorization, CORS, upload, download, streaming,
      and analysis smoke tests against production using disposable data.
- [ ] Monitor Oracle service health, reverse-proxy logs, Worker errors, and
      application errors.
- [ ] If any critical check fails, stop rollout and execute the separately
      approved rollback plan. Do not change database schema as part of an
      application rollback.
- [ ] Record final production commit, Worker version, Pages build identity,
      acceptance results, and rollback target.

## Current status

**NOT READY FOR PRODUCTION CUTOVER.**

Use the live PR #159 head SHA as the authoritative current branch head;
the most recent checklist refresh is documentation-only and does not change
the reviewed application code. GitHub compare during this review confirmed
86 commits ahead of main and 0 behind; main remains
`6cc83a251c4ac4d008fcd6b21f2fbfb1a11640c5`. PR #159 remains open, draft,
and unmerged. Six of seven PR-associated workflows passed for the reviewed
application-code head. InsightFlow Backend CI run `46367864353` remains in
progress; do not reuse earlier-SHA success as current-head evidence.

The Flutter artifact passed at earlier SHA
`5629cafc9212784a93e2a4946b641a1056b252f3`, not at the reviewed application-code head. It
uses placeholder configuration and proves the non-publishing build contract,
not live authentication or Oracle connectivity.

The Worker has an `ORACLE_VPC` binding for the expected tunnel, but source
configuration does not prove that the configured loopback destination is
routable from the VPC execution context. Cloudflare Preview Builds remain
disabled and no active candidate Preview URL has been verified. Enabling
Preview Builds and configuring a separate safe Preview Base remains an
owner-approval gate.

Oracle billing/Always Free confirmation, live VM/service/firewall/HTTPS
verification, Worker-to-Oracle routing proof, controlled authenticated
acceptance, complete PR review, and production release approvals remain
outstanding. The Oracle runbook's Ubuntu assumption must be checked against
the actual target VM OS before installation steps are used.

Production Pages, production Worker routing, database state, Oracle VM
configuration, and Render have not been changed by this checklist refresh.
A repository test, artifact build, healthy tunnel connector, or local VM
health check does not prove that the public Cloudflare-to-Oracle production
path works. Mark a gate complete only with evidence from the exact environment
and commit being released.
