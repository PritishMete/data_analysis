# Oracle Live Acceptance Matrix

This matrix separates repository evidence from owner-controlled live verification. A
repository test is not evidence that the Cloudflare Worker reaches the Oracle VM.

Candidate under review: `codex/v12-integration`

## Final evidence classification

For candidate `9627805cda3b46c5790d08fdaf72918dd02a7c30`:

| Evidence class | Status | Boundary |
|---|---|---|
| Exact-SHA automated CI | PASS | Seven PR workflows completed successfully for this SHA. |
| Repository inspection | PASS | Backend, Flutter, Worker, workflow, storage, and runbook contracts reviewed. |
| Exact-SHA Flutter artifact | OWNER ACTION REQUIRED | The workflow defines `workflow_dispatch`, but the connected GitHub interface used for this review cannot dispatch it. Start it manually from Actions on `codex/v12-integration`, then verify the run's `head_sha` equals `9627805cda3b46c5790d08fdaf72918dd02a7c30` and inspect the uploaded artifact. No artifact is claimed until that succeeds. |
| Oracle VM verification | OWNER/LIVE | Requires read-only checks on the intended VM. |
| Cloudflare VPC verification | OWNER/LIVE | Requires a provider-issued Preview or approved verification URL. |
| Authenticated end-to-end acceptance | OWNER/LIVE | Requires disposable identities and data in an approved verification window. |
| Production cutover | APPROVAL REQUIRED | No merge, deployment, traffic switch, or Render retirement is authorized here. |

## Exact-SHA Flutter artifact trigger

The non-publishing workflow `.github/workflows/flutter-web-artifact.yml` supports both a push trigger and `workflow_dispatch`. Because this connected GitHub interface cannot dispatch workflows, an owner must open **Actions → Build Flutter web artifact for candidate verification → Run workflow**, select `codex/v12-integration`, and start the run. Confirm the run's commit SHA is exactly `9627805cda3b46c5790d08fdaf72918dd02a7c30`; a run on any other SHA is not evidence for this candidate. Inspect the uploaded artifact for the SHA stamp, root base href, Oracle Worker origin, absence of Render hostname, and absence of credential/private-key markers. Placeholder Supabase/Firebase configuration proves build structure only, not real authentication or live Oracle connectivity.

## Owner-run read-only verification

Run these commands only on the owner-confirmed Oracle VM; redact hostnames, addresses, credentials, tokens, and customer data from retained output:

```bash
hostnamectl
cat /etc/os-release
systemctl is-active insightflow
systemctl is-enabled insightflow
sudo ss -ltnp | grep -E '127\.0\.0\.1:8000|0\.0\.0\.0:8000|\[::\]:8000' || true
curl --fail --silent --show-error http://127.0.0.1:8000/health
systemctl is-active cloudflared
sudo nft list ruleset | grep -E '8000|443|22' || true
sudo journalctl -u insightflow --since '-15 min' --no-pager \
  | sed -E 's/(Bearer )[A-Za-z0-9._~-]+/\1[REDACTED]/g; s/((password|secret|token|api[_-]?key|credential)[=:][[:space:]]*)[^[:space:]]+/\1[REDACTED]/gi'
```

Expected results: the intended VM and OS are confirmed; `insightflow` is active/enabled; Uvicorn listens only on `127.0.0.1:8000`; local health returns a non-sensitive healthy response; `cloudflared` is active; firewall output does not expose port 8000; logs contain no secrets or user data.

For the owner-approved live window, use only disposable identities/data:

```bash
curl -i https://<APPROVED_API_HOST>/health
curl -i https://<APPROVED_API_HOST>/v1/authz/me
curl -i -X OPTIONS https://<APPROVED_API_HOST>/v1/authz/me \
  -H 'Origin: https://insightflow-3e8.pages.dev' \
  -H 'Access-Control-Request-Method: GET'
curl -i -X OPTIONS https://<APPROVED_API_HOST>/v1/authz/me \
  -H 'Origin: https://unapproved.example' \
  -H 'Access-Control-Request-Method: GET'
```

Expected results: health succeeds; protected access without valid authorization is denied; the Pages origin receives the intended CORS headers; an unapproved origin receives no allow-origin grant. Upload/download, cross-user/workspace denial, chunked streaming, and normal-path/no-Render evidence require the separate acceptance procedure and redacted provider traces.

## Repository and disposable-environment checks

| Requirement | Endpoint/component | Expected result | Evidence | Scope |
|---|---|---|---|---|
| Backend startup | `main:app`, systemd template | Imports and starts with the verified runtime and server-side environment | Backend CI, Python compilation, service-template review | Repository/CI |
| Public health contract | `GET /health` | Healthy response without exposing secrets or private paths | Backend smoke tests; owner live response capture | Both |
| Backend origin | Flutter `backend_origin.dart` and production workflow | Oracle Worker origin is selected; Render is rejected from maintained runtime/bundle | Flutter contract tests and artifact scan | Repository/CI |
| Authenticated transport | Flutter authenticated transport | Bearer/session headers, workspace/resource context, failures, and cancellation remain protected | Flutter transport/privacy tests | Repository/CI |
| Auth token states | Supabase verification and auth middleware | Missing/malformed/invalid/expired/revoked credentials fail closed; unverified identities receive policy-defined denial | Authorization tests and exact CI results | Repository/CI |
| Workspace isolation | Authz middleware and managed-dataset routes | Cross-user, cross-workspace, inactive/revoked membership, and wrong-resource requests are denied | Authorization acceptance tests | Disposable CI |
| Dataset ownership | Managed dataset routes/service | Only authorized owner/branch/grant scope can upload, replace, delete, or create copies | Storage/lifecycle tests | Disposable CI |
| Upload lifecycle | Upload intent, multipart upload, cancellation | Size/type/identity/revision checks run before storage; cancelled/failed uploads do not publish READY state | Storage lifecycle tests | Disposable CI |
| Download lifecycle | Managed download routes and stream adapter | Authorized complete content, safe headers, disconnect/replay handling; unauthorized requests fail closed | Streaming and acceptance tests | Disposable CI |
| Database safety | Acceptance guard and runner | Explicit loopback disposable PostgreSQL only; explicit non-default port; port 5432 rejected; cleanup verified | Guard tests, PostgreSQL CI logs, teardown evidence | Disposable CI |
| Error handling | FastAPI routes and middleware | Client responses are sanitized; diagnostics contain no credentials, tokens, or customer data | Security tests and review | Repository/CI |
| Artifact security | Flutter artifact workflow | Root base href, Oracle origin, SHA stamp, no Render hostname, credentialed database URL, or private-key marker | Artifact workflow and uploaded artifact | Repository/CI |

## Owner-controlled live verification

Use disposable test identities and disposable test data only. Capture UTC
timestamps, exact candidate SHA, HTTP status, selected safe response headers,
and redacted request/response evidence.

| Check | Endpoint/component | Expected result | Evidence to retain | Scope |
|---|---|---|---|---|
| VM identity | Oracle VM console and read-only VM runbook | Intended VM, region, OS, service account, and release directory confirmed | Redacted command output and console identity | Owner/live |
| Local service | `http://127.0.0.1:8000/health` on VM | FastAPI healthy; Uvicorn listens only on loopback | Status/body classification, `ss` output, timestamp | Owner/live |
| Reverse proxy | Approved HTTPS API hostname `/health` | TLS hostname valid; HTTPS proxy returns healthy response | Status, certificate/hostname, safe headers | Owner/live |
| Worker route | Cloudflare Worker preview or approved verification URL | Worker reaches the intended Oracle VPC/tunnel destination; no Render fallback | Provider build/preview ID and redacted request trace | Owner/live |
| HTTPS enforcement | Worker HTTP and HTTPS endpoints | Plain HTTP redirects/rejects safely; HTTPS preserves method/path/query/body semantics | Status, Location, method-preservation evidence | Owner/live |
| CORS allow | Pages origin preflight and safe request | Exact Pages origin is allowed with required methods/headers | Preflight status and CORS headers | Owner/live |
| CORS deny | Unapproved origin preflight/request | No allow-origin grant and no protected data disclosure | Status and response headers | Owner/live |
| Unauthenticated denial | Protected API route, e.g. `/v1/authz/me` | Missing/malformed credentials receive authentication denial | Status and sanitized body | Owner/live |
| Authenticated identity | `/v1/authz/me` with disposable identity | Correct user/principal/workspace context returned without unrelated tenant data | Redacted response and identity fixture ID | Owner/live |
| Cross-user isolation | Managed dataset download/rows/profile | Another disposable user receives authorization denial | Status, sanitized body, fixture IDs | Owner/live |
| Cross-workspace isolation | Same route with a different workspace selector | Request fails closed; selector cannot override server authorization | Status and relevant safe headers | Owner/live |
| Upload | Managed upload intent and multipart upload | Valid disposable CSV succeeds only with scoped consent, owner/resource identity, and current revision | Intent/status evidence, checksum, resource ID | Owner/live |
| Download | Managed dataset download | Complete CSV content, expected content type/disposition, no cross-tenant data | Hash/size, headers, redacted fixture ID | Owner/live |
| Chunked transfer | Upload/download through Worker and Oracle | Chunk order/content preserved; cancellation does not publish incomplete state | Chunk hashes, completion/cancellation status | Owner/live |
| Analysis contract | Metadata-only or disposable dataset analysis route | Expected response/status; no raw data leaves scope without explicit consent | Safe request summary and response envelope | Owner/live |
| Upstream failure | Controlled non-production failure window | Sanitized 5xx response; no private address, stack trace, token, or credential | Redacted response and provider logs | Owner/live |
| Normal production path | Pages bundle and Worker request trace | Requests target Oracle Worker/Oracle path; Render is not contacted | Bundle scan plus provider/request evidence | Owner/live |
| Billing | Oracle Console | VM cost/Always Free eligibility explicitly confirmed | Console evidence; never infer from shape | Owner/live |

## Prohibited evidence

The following do not count as live acceptance:

- A repository unit test alone
- A successful Flutter build alone
- A Worker build without a reachable preview or route trace
- `GET /health` without authenticated route checks
- Historical acceptance evidence from another SHA
- Requests using production credentials or customer data
- Any test against port 5432, production, QA, or a real user database

## Cutover gate

Do not merge, deploy, switch traffic, or retire Render until all owner-controlled
checks above are complete, the exact tested SHA is recorded, rollback is
available, and the owner explicitly approves production cutover.
