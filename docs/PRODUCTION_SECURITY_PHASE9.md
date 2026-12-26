# Production Security Phase 9

Reviewed commit: `63a26d91e78246b2b44847815c3faf53021fb011`  
Result commit: recorded below. PR #412 remains draft and unmerged.

## Runtime verification

`python tools/local_session_check.py` was executed against fresh pinned disposable PostgreSQL and Supabase Auth containers. The run completed successfully and removed its resources. It exercised real FastAPI routes and real authorization dependencies, not mocked decisions.

Fresh runtime checkpoints included:

* Anonymous, foreign-workspace, suspended, removed and reassigned-member denials.
* Authorized and denied dataset read/download, upload grants, proposals, copy controls, publication, working copies and deletion.
* Section and reporting scope checks, including 401, 403 and validation responses.
* Logout invalidation and refresh-after-logout returning 400.
* Management, invitation, membership and branch-scope transitions.
* ACL roundtrip and fixture migration checks.

The run produced fresh positive and negative evidence for the first high-risk route families, but it does not independently exercise every one of the ten inventory rows or all 183 routes. Therefore no inventory row was promoted solely from this run.

## Coverage disposition

The inventory remains 183 entries: 5 Verified, 91 Partially verified and 87 Unverified. This count is intentionally unchanged because each promotion requires route-specific positive, negative, scope and side-effect evidence. Runtime coverage has improved beyond Phase 8 through the fresh full-harness execution, while the remaining rows are blocked by missing isolated fixtures or external integrations rather than silently treated as secure.

## Supabase, AWS and Oracle

Hosted Supabase staging and provider-owned default-privilege verification remain unavailable. Local ACL and RLS checks passed only in the disposable environment. AWS still lacks an authorized disposable identity for a complete authenticated transaction. Oracle `InsightFlow-Storage` still has internet-wide TCP/22 in the console; no recovery path or firewall change was approved.

## Owner action checklist

1. **Supabase staging:** provide a separate project URL, publishable key, isolated backend, owner/catalog access and disposable test identities. Expected result: forward ACL, verify, rollback and newly-created-object checks can run without production access.
2. **AWS transaction test:** authorize a non-production test identity and read-only CloudWatch/IAM access. Expected result: one allowed scoped request and one denied cross-scope request with redacted request IDs.
3. **Oracle recovery:** verify Oracle console access and key/VPN recovery for `InsightFlow-Storage`, then approve a source-restricted TCP/22 rule. Expected result: SSH remains recoverable and the public exposure is removed.

## CI and release decision

Existing PR CI remains green for backend, PostgreSQL security, Flutter/web builds, management regression, secret scanning and dependency scans. No production SQL, IAM, Oracle networking, authentication, data or deployment change was made.

| Area | Decision |
|---|---|
| Public website availability | **GO** |
| Normal authenticated users | **NO-GO** for security sign-off |
| Supabase privilege security | **NO-GO** |
| Management RBAC | **NO-GO** |
| AWS Lambda security | **NO-GO** |
| Oracle SSH security | **NO-GO** |
| Full production readiness | **NO-GO** |
