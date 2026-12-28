# Production Security Phase 25

Reviewed commit: `06dd4c884809fe061214c1d5ded8fc8e26fedf85`  
PR #412 remains draft and unmerged.

## Gate status

| Gate | Status | Evidence | Remaining action |
|---|---|---|---|
| Public website | VERIFIED | Previous HTTP 200 availability check | Continue normal monitoring |
| Local application/RBAC | VERIFIED | Disposable PostgreSQL/Auth, HTTP, mutation and adversarial suites previously passed | None for local evidence |
| Supabase hosted runtime | PARTIALLY VERIFIED | Read-only SQL Editor/catalog inspection | Isolated hosted project and disposable identities for RLS transactions |
| AWS authenticated transaction | PARTIALLY VERIFIED | Lambda function, region, image tag and digest inspected | Authorized synthetic identity and safe allowed/denied transaction |
| Oracle host verification | BLOCKED | Oracle console previously failed DNS resolution | Restore console or provide tested SSH key/VPN recovery |
| Full platform readiness | NOT VERIFIED | Mandatory hosted gates incomplete | Close the three external actions above |

## Tests executed

The requested path `python -m pytest tests/test_authz -q --tb=short` could not run because `tests/test_authz` is not a repository path. The existing PostgreSQL authorization module was then collected directly:

```text
python -m pytest tests/test_authz_assignment_index_postgres.py -q --tb=short
```

Result: **25 skipped** because no disposable `AUTHZ_TEST_DATABASE_URL` was configured in this shell. This is accurately reported as skipped, not passed. The previously recorded disposable run of the same module remains valid evidence for the earlier commit.

## Endpoint inventory

No new endpoint-specific hosted evidence was obtained. The inventory remains 183 entries: 5 Verified, 92 Partially Verified and 86 Unverified.

## Required user actions

1. Provide an isolated Supabase staging project, non-production Auth identities and owner-level catalog access, then run the existing ACL/RLS transaction checklist.
2. Provide an AWS disposable test identity and designated workspace, with read-only CloudWatch/IAM access, for one allowed and one denied request.
3. Restore Oracle console access or provide a tested key/VPN recovery path for `InsightFlow-Storage`.

No production SQL, RLS, IAM, credentials, data, Oracle networking or deployment changes were made. Public availability remains **VERIFIED**; full platform readiness remains **NOT VERIFIED**.
