# Production Security Phase 5

Reviewed commit before this phase: `eed40bc4f59c6697cbd00760374c00b166d5c364`  
Final phase commit: recorded below after the report is committed.  
PR #412 remains open, draft and unmerged.

## Remediation executed and evidence

The repository already contains the reviewed ACL forward, verification and rollback scripts. They were not run against production. A disposable local PostgreSQL/Auth environment was created by `tools/local_session_check.py` using pinned container images.

The run completed successfully and removed its disposable resources. Evidence included:

* ACL roundtrip passed.
* Local fixture migration passed.
* Signup, token, invitation mailbox and logout flows passed.
* Refresh after logout returned 400.
* Anonymous, foreign-workspace, suspended, removed and reassigned-member denials passed.
* Dataset read/download, upload-grant, proposal, copy-control, publication, working-copy and deletion workflows exercised both allowed and denied paths.
* Section, reporting, management and conversation checks passed.

One expected fixture path returned HTTP 500 before the valid destructive request completed; the test continued and the authorized delete then returned 200. This is recorded as a fixture/application error to investigate, not as proof of a security pass.

The separate ACL pytest invocation is environment-dependent when run outside the helper. In the disposable helper, the ACL checkpoint passed. No production state was changed.

## Endpoint and RBAC status

The inventory remains 183 entries:

| Classification | Count | Disposition |
|---|---:|---|
| Verified | 5 | Public contracts with positive and negative assertions |
| Partially verified | 91 | Real workflow evidence exists, but not every role/scope/side-effect combination is covered |
| Unverified | 87 | No complete workflow evidence; still release-blocked |

The local suite verifies representative Organization Owner, Branch Head, Manager, Team Lead, employee, suspended, removed and reassigned flows. It does not establish all 183 endpoints or hosted Supabase behavior. No endpoint was upgraded merely because it returned 401 or 403.

## Supabase ACL disposition

**Remediated, awaiting approval.** The forward script covers the 32 affected public tables and seven sequences, preserves the two dataset policy SELECT dependencies, and rejects ACL drift. Staging remains unavailable. A separate staging project, owner connection, non-production Auth keys and isolated backend are required before production approval. Provider-owned default privileges remain an external blocker.

## AWS Lambda disposition

**Partially verified.** Console evidence confirms the deployed function is healthy in `ap-southeast-2`, application authentication is required despite Function URL `NONE`, and the observed role has basic logging plus a scoped Step Functions permission. A complete authenticated transaction, resource-policy review and independent image provenance check remain outstanding. No IAM or Lambda settings were changed.

## Oracle SSH disposition

**Blocked by external dependency.** The console shows internet-wide TCP/22 on `InsightFlow-Storage`. Host-level SSH settings and a tested recovery path are unavailable. No firewall or VM change was made. Restriction requires tested key/VPN/console recovery and explicit approval.

## Test infrastructure

`python tools/local_session_check.py` completed successfully with the pinned disposable containers and printed the checkpoints above. Tests were not weakened or skipped. Hosted staging and complete CI workflow execution remain unavailable from this environment.

## Required approvals and next actions

1. Provision isolated Supabase staging and run the ACL forward/verify/rollback sequence.
2. Obtain provider-owner treatment for default privileges.
3. Complete the remaining 87 endpoint workflow assertions with side-effect checks.
4. Complete authenticated Lambda transaction and resource-policy verification.
5. Establish Oracle recovery access, then approve a narrow SSH ingress rule.

## Release decision

| Area | Decision |
|---|---|
| Public website availability | **GO** |
| Normal authenticated users | **NO-GO** for unrestricted security sign-off |
| Supabase privilege security | **NO-GO** until staging and approval |
| Management RBAC | **NO-GO** |
| AWS Lambda security | **NO-GO** pending remaining evidence |
| Oracle SSH security | **NO-GO** |
| Full production readiness | **NO-GO** |

No production SQL, IAM, Oracle networking, data, authentication settings or deployment were changed.
