# Production Security Phase 10

Reviewed commit: `59db30d4430379749be2131ee727fe3dc6f2ce5e`  
PR #412 remains draft and unmerged.

## Endpoint evidence reconciliation

The Phase 9 runtime harness was mapped to its actual route families. It exercised real HTTP handlers and persistence, including dataset reads/downloads, upload grants, proposals, copy controls, publication, working copies, membership transitions, section scope, reporting, conversation state and diagnostic sessions.

One inventory upgrade is supported by endpoint-specific evidence:

* `POST /v1/diagnostics/sessions` is now **Partially verified**. The disposable HTTP tests `test_diagnostic_http_claim_is_single_winner_under_concurrency` and `test_diagnostic_http_endpoints_use_disposable_postgres` produced successful session creation plus invalid/duplicate claim denials. Expiry, ownership side effects and foreign-scope assertions remain missing, so it was not marked Verified.

Current inventory counts are now:

| Status | Count |
|---|---:|
| Verified | 5 |
| Partially verified | 92 |
| Unverified | 86 |
| Total | 183 |

No other row was upgraded because shared-helper or workflow evidence did not independently assert that route's positive operation, negative operation, scope and side effects. The remaining 86 unverified entries have their missing scenarios recorded in the inventory.

## Supabase and provider defaults

Local disposable ACL/RLS/session evidence remains reproducible. No hosted staging project was identified, so provider-owned defaults, hosted role inheritance and newly-created-object behavior remain external blockers. Production was not used as a substitute.

## AWS and Oracle

AWS still lacks an authorized disposable identity for a complete authenticated transaction and denied cross-scope transaction. Oracle `InsightFlow-Storage` still has internet-wide TCP/22; console-only access did not establish host recovery or permit a safe firewall change.

## CI and changes

The change is limited to the endpoint inventory and this reconciliation report. Existing PR CI previously passed backend, PostgreSQL security, Flutter/web build, management regression, dependency and secret scans. No production SQL, IAM, Oracle networking, authentication, data or deployment change was made.

## Owner actions

1. Provide isolated Supabase staging URL, publishable key, owner/catalog access, non-production Auth identities and backend deployment.
2. Authorize a non-destructive AWS test identity and CloudWatch/IAM read access for one allowed and one denied request.
3. Verify Oracle console/key/VPN recovery, then approve a source-restricted SSH rule and retain rollback access.
4. Supply fixtures for the remaining 86 endpoints, especially management assignments, role mutation, grants, invitations, Oracle uploads and profile/account operations.

## Release decision

Public website availability is **GO**. Supabase privilege security, management RBAC, AWS transaction security, Oracle SSH security and full production readiness remain **NO-GO**. No security exception was accepted and no production change was applied.
