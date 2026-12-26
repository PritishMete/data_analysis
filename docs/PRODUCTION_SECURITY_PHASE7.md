# Production Security Phase 7

Reviewed commit: `5259ef4fe6e5fd9392e0196772b1a07f3e9d7620`  
Branch: `codex/database-privilege-reconciliation`  
PR #412 remains open, draft and unmerged.

## Coverage disposition

The authoritative inventory remains 183 method/route entries: 5 Verified, 91 Partially verified and 87 Unverified. The 87 rows were not promoted without real positive, negative, scope and side-effect evidence. Their common missing dependency is a disposable role/resource fixture or an isolated hosted service for the route's external integration. This is an evidence gap, not a confirmed authorization bypass.

The Phase 5 disposable suite remains the strongest reproducible evidence. It covers representative owner, branch-scoped manager/lead, employee, suspended, removed and reassigned flows, dataset access, grants, proposals, publication and working copies. It does not prove all 183 routes or hosted provider behavior.

## Supabase and PostgreSQL

No authorized hosted staging project was identified. Local disposable PostgreSQL/Auth validation is complete, but it cannot attest to provider-owned defaults. The exact next action is to provision a non-production Supabase project and run the existing `browser_acl.sql`, `browser_acl_verify.sql`, `browser_acl_rollback.sql` and default-privilege probes there. Production remains untouched.

The unresolved risk is future objects inheriting provider-managed grants, plus the known 32-table/seven-sequence browser ACL snapshot. Classification: **Blocked by external dependency**.

## AWS Lambda

Console evidence confirms the deployed function, region, application-auth requirement, execution trust and observed role policies. No safe disposable authenticated transaction account was available in this review. Resource-policy completeness and transaction evidence remain **Partially verified**. Required manual action: provide an isolated test identity and authorize a non-destructive authenticated request plus a denied cross-scope request, with CloudWatch request IDs redacted in the report.

## Oracle SSH

The Oracle console still shows internet-wide TCP/22 on `InsightFlow-Storage`. Host SSH configuration, alternate recovery and listening services were not available through the authorized console-only path. No networking change was made. Classification: **Blocked by external dependency**. Required action: establish console/key/VPN recovery, test it, then approve a narrow ingress rule with rollback.

## Regression and availability

The existing PR CI checks previously passed for backend, PostgreSQL security, Flutter/web build, management regression, dependency and secret scans. The public website remains online. No authentication, RBAC, SQL, IAM, Oracle or deployment settings were changed in this phase.

## Final decision

| Area | Decision |
|---|---|
| Public website availability | **GO** |
| Normal authenticated users | **NO-GO** for security sign-off |
| Supabase privilege security | **NO-GO** |
| Management RBAC | **NO-GO** |
| AWS Lambda security | **NO-GO** pending authenticated transaction evidence |
| Oracle SSH security | **NO-GO** |
| Full production readiness | **NO-GO** |

No critical finding was silently removed. The remaining work requires owner-controlled staging, disposable authenticated identities and approved Oracle recovery access; it cannot be completed safely by changing repository code alone.
