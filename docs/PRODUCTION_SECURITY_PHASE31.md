# InsightFlow Production Security Phase 31

Previous Phase 30 commit: `40e03505cc2094f7542b8a6b12c5cf1097b2de50`  
Branch: `codex/database-privilege-reconciliation`

## Executive summary

Authenticated browser sessions were inspected read-only. Supabase and AWS dashboards were accessible; Oracle remained unavailable. The observations refresh hosted configuration/catalog evidence but do not establish authenticated RLS or deployed authorization transactions. No secrets were extracted, no browser cookies were accessed, and no production mutation was performed.

## Supabase browser evidence

- Project dashboard observed: `zfdgwnipdyrpbardqoql`.
- SQL Editor was open with the existing catalog ACL query.
- The visible result contained five `insightflow_dataset_worker` `SELECT` grants on `organization_members` columns. This is catalog evidence only; it is not proof of anonymous or authenticated RLS behavior.
- No suitable isolated role identities, disposable records, or approved mutation test context were established in the dashboard session.

Status: **PARTIALLY VERIFIED**. Required closure remains hosted authenticated tests for organization/branch isolation, role boundaries, suspension/revocation and denied-write side effects using non-production identities.

## AWS browser evidence

- Lambda function observed: `insightflow-backend`.
- Region: `ap-southeast-2`.
- Function ARN was visible in the console.
- Function URL was visible and configured for application access.
- Container image tag was visible, with resolved digest `sha256:74b87bc31044522a8022e92a3b5fbc04415273fdbf893f182f9cf05d51cf4fd3`.
- Architecture displayed as `x86_64`.
- No authenticated application transaction was executed; no test identity or isolated workspace was available in the console session.

Status: **PARTIALLY VERIFIED**. Configuration inspection does not prove identity propagation, role enforcement, cross-tenant denial, revocation, or rollback behavior.

## Oracle recovery investigation

The Oracle tab remained on the prior console failure: `login.ap-mumbai-1.oraclecloud.com` could not resolve (`ERR_NAME_NOT_RESOLVED`). No VM inventory, SSH session, service state, ports, logs, TLS, or upload lifecycle evidence was obtained.

Status: **BLOCKED**. Required action is restoration of Oracle Console access for the correct tenancy/region or an approved existing SSH/VPN path and username. Private keys must not be sent or committed.

## Endpoint inventory

No endpoint-specific runtime authorization evidence was added. Inventory remains 183 records: 5 Verified, 92 Partially Verified and 86 Unverified. Dashboard access, catalog inspection, Lambda configuration and authenticated authorization transactions remain separate evidence levels.

## Production decision

| Gate | Status | Evidence | Remaining action |
|---|---|---|---|
| Public website | VERIFIED | Prior availability evidence | Continue monitoring |
| Local application/RBAC | VERIFIED | Disposable PostgreSQL/Auth and HTTP regression evidence | Rerun on relevant code changes |
| Supabase hosted runtime | PARTIALLY VERIFIED | Authenticated dashboard and read-only catalog query | Obtain isolated identities and execute hosted RLS tests |
| AWS authenticated runtime | PARTIALLY VERIFIED | Live Lambda identity, image digest and configuration | Execute safe authorized/denied transaction tests |
| Oracle host verification | BLOCKED | Console DNS/access failure | Restore Console or approved SSH/VPN recovery |
| Full platform readiness | NOT VERIFIED | Mandatory hosted gates remain open | Close all external gates and obtain approval |

Recommendation: **NO-GO for full platform production readiness**. Keep the public website available and management functionality restricted where authorization evidence is incomplete.
