# Production Security Phase 22

Reviewed commit: `2e1f9242bc6deaf2a816c242de2faa6d79ec9e0e`  
PR #412 remains draft and unmerged.

## Hosted evidence

### Supabase

The authenticated Supabase SQL Editor was available for read-only inspection. The visible catalog result confirmed the browser-role privilege query and showed no `anon` TRUNCATE rows; the only visible rows were `insightflow_dataset_worker` column SELECT grants on `organization_members`. Earlier read-only catalog evidence remains the authoritative broader snapshot: 50 public RLS-enabled tables, 42 without policies, 32 tables with excessive browser grants and seven sequences with browser grants. No hosted mutation, policy change or production record change was performed. Hosted transaction behavior and provider-owned defaults remain **Partially Verified**, not closed.

### AWS Lambda

The AWS console showed `insightflow-backend` in `ap-southeast-2`, Function URL configuration and the deployed container image tag `ee5d7217366c70699233d71846abde88bf5c16ae-pinned` with resolved digest `sha256:74b87bc31044522a8022e92a3b5fbc04415273fdbf893f182f9cf05d51cf4fd3`, architecture x86_64. This verifies deployment identity/configuration inspection only. No authenticated transaction or destructive request was sent. IAM/resource-policy completeness and deployed authorization behavior remain **Partially Verified**.

### Oracle

The saved Oracle login tab was unreachable with `ERR_NAME_NOT_RESOLVED`. No SSH session, host inspection or network change was attempted. VM responsibility, recovery access, upload integration and TCP/22 remediation remain **Blocked**.

## Cross-infrastructure status

| Blocker | Status | Evidence | Required next action |
|---|---|---|---|
| Hosted Supabase transaction/default privileges | Partially Verified | Read-only SQL Editor/catalog evidence | Isolated staging project and owner-level transaction tests |
| AWS authenticated transaction | Partially Verified | Lambda identity, image digest and configuration | Disposable authorized identity and one allowed/denied request |
| Oracle VM/SSH/upload | Blocked | Console login unavailable | Restore console access or provide tested key/VPN recovery |

The 183-endpoint inventory remains 5 Verified, 92 Partially Verified and 86 Unverified. Local adversarial and integration suites remain valid, but external inspection did not justify endpoint promotions.

No production SQL, IAM, Oracle networking, authentication, data or deployment change was made. Public website availability remains **GO**; full production readiness remains **NO-GO**.
