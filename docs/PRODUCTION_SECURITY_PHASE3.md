# Production Security Phase 3

Reviewed commit: `a908f72422494d5f56a84c7ceecf0fdc4001a4f4`  
Branch: `codex/database-privilege-reconciliation`  
PR: #412 (kept open and unmerged)

## Independent SQL review

The three browser ACL scripts were reviewed line by line and compared with the hosted read-only catalog snapshot recorded in `docs/PRODUCTION_REMEDIATION_PHASE2.md`.

The forward and rollback scripts cover the same 32 public tables and seven sequences. They require execution by `postgres`, require the object owner to be `postgres`, reject client-role inheritance/BYPASSRLS, reject new client policies, reject ACL drift, and verify effective privileges after the change. The forward script removes browser grants while preserving `authenticated SELECT` on `dataset_authorization` and `resource_grants`, which are referenced by existing dataset policies. The rollback restores the captured browser grants and preserves those two SELECT grants.

The scripts are transaction-scoped `DO` blocks, but they are not idempotent in the permissive sense: a repeated run or any ACL drift aborts rather than silently changing a different snapshot. This is appropriate for a privileged, manually approved change. The scripts do not alter schema, functions, views, ownership, RLS, or default privileges.

### Review findings

* Confirmed: direct browser grants are removed only from the reviewed target set.
* Confirmed: service-role and worker grants are untouched by these scripts.
* Confirmed: existing dataset policy dependency is preserved for the two exception tables.
* Gap: the scripts do not remediate `ALTER DEFAULT PRIVILEGES`; future objects can still inherit provider-owned grants. This requires a separate owner/provider action and must not be folded into this snapshot script.
* Gap: the scripts do not cover non-public schemas, views, routines, or provider-managed objects. The verify script reports public views/materialized views and policy dependencies, but hosted owner-level default ACL evidence is still required.
* Gap: hosted staging has not been provided, so application compatibility and rollback have not been independently reproduced against Supabase.

No production SQL was executed.

## Before/after privilege matrix

| Object class | Hosted observed before | Proposed after | Rollback |
|---|---|---|---|
| 32 reviewed public tables | `anon` and `authenticated` had direct admin grants including TRUNCATE, REFERENCES and TRIGGER | No browser grants; `authenticated SELECT` retained only on `dataset_authorization` and `resource_grants` | Restore the snapshot grants, abort on drift |
| 7 reviewed sequences | Browser SELECT/USAGE/UPDATE effective | No browser sequence grants | Restore the snapshot grants |
| `service_role`, worker and owner grants | Not changed by this script | Not changed | Not changed |
| defaults, schemas, views, functions | Outside script scope | No change | No change |

The hosted snapshot identified 50 public RLS-enabled tables, 42 without policies, 31 of those with browser-role grants, and 32 tables with the reviewed direct browser privileges. These remain a release blocker until the approved change is staged and verified.

## Staging status

No separate staging Supabase project/backend was available in the connected consoles. Production was not used as a substitute. Required evidence before approval:

1. Disposable staging project and backend using non-production secrets.
2. Owner ACL/default-privilege snapshot.
3. Forward SQL execution and post-change catalog/effective-privilege checks.
4. Authenticated dataset read/create/update/delete workflows and service-role checks.
5. Browser-role denial of TRUNCATE, REFERENCES, TRIGGER, sequence use and direct table access.
6. Rollback execution and exact privilege restoration.

## RBAC and endpoint verification

The inventory remains 183 entries: 5 verified public contracts, 91 partially verified, and 87 unverified. Local disposable Auth and backend regression checks pass, including cross-workspace, reassigned, downgraded, suspended and removed-member denials. This is not equivalent to full endpoint-by-endpoint hosted verification. No endpoint was upgraded solely from a middleware response or static inspection.

## AWS Lambda

Console evidence confirms the `insightflow-backend` function is running in `ap-southeast-2`, x86_64, 2048 MB, 15-minute timeout, Function URL auth `NONE`, and application auth required. The execution role trusts Lambda and has the basic logging policy plus a narrowly scoped Step Functions policy. A three-hour CloudWatch sample showed 52 invocations and zero errors. Resource-policy completeness, an authenticated transaction, and source-image provenance still need independent staging or owner-controlled verification.

## Oracle Cloud

The Oracle console showed one running root-compartment VM, `InsightFlow-Storage`, on an internet-facing subnet with TCP/22 allowed from the internet. Its production responsibility, host configuration, SSH authentication, tunnel status and listening services were not verified because only console evidence was authorized. No ingress change was made. Restricting SSH requires a tested key/VPN/console recovery path and explicit approval.

## Controlled rollout and rollback plan

1. Obtain an isolated staging project and owner-level SQL access.
2. Run the read-only snapshots and independent review.
3. Apply the forward ACL script in staging only, then run application and negative privilege tests.
4. Run rollback in staging and compare the exact ACL snapshot.
5. Obtain explicit production approval for the exact SQL and rollback pair.
6. Apply once in a maintenance window, verify public health, authenticated smoke tests and the catalog snapshot.
7. Roll back only if the approved verification criteria fail.

## Release decision

| Area | Decision |
|---|---|
| Public website availability | **GO** — no outage or production change introduced |
| Normal authenticated user access | **NO-GO** for unrestricted release evidence; hosted auth/data regression remains incomplete |
| Supabase privilege security | **NO-GO** — fix prepared, staging and approval required |
| Management RBAC | **NO-GO** — 87 endpoints remain unverified |
| AWS Lambda security | **PARTIAL / NO-GO** — runtime evidence is positive, authenticated transaction and full IAM/resource-policy review remain |
| Oracle SSH security | **NO-GO** — internet-wide SSH remains unremediated pending safe access plan |
| Full production readiness | **NO-GO** |

Estimated remaining work is 1–2 focused review cycles after staging access is available. No production data, privileges, IAM settings, Oracle networking, or website deployment were changed.
