# Production Security Phase 15

Reviewed commit: `3bc010482e30de84045183ef0cfb3ad1c3607a26`  
PR #412 remains draft and unmerged.

## Runtime expansion

The existing PostgreSQL authorization module was run in full against a disposable PostgreSQL 16 container using the repository fixture and migration runner:

```text
python -m pytest tests/test_authz_assignment_index_postgres.py -q --tb=short
```

Result: **25 passed in 110.72s**, 0 failed, 0 skipped. All 25 collected tests executed. The prior Phase 14 selector had deselected 24 tests; those were unrelated to the selected single test, not hidden failures.

The run exercised real FastAPI route registration and HTTP clients for diagnostic sessions, diagnostic events, management role transitions and owner diagnostic scope. It also verified invitation role boundaries, current membership checks, delegation scope, revocation rollback, browser ACL roundtrip, future privilege behavior and denied client-role administration. Database state assertions were included for denied mutations and rollback paths.

## Coverage and inventory

The run materially expands runtime evidence but does not justify unsupported row promotions. The inventory remains:

| Classification | Count |
|---|---:|
| Verified | 5 |
| Partially verified | 92 |
| Unverified | 86 |
| Total | 183 |

The existing inventory already maps the covered management and diagnostic routes to their test names. Routes outside those exact assertions remain partial or unverified. Shared middleware evidence was not used to upgrade unrelated endpoints.

## Security results

No reproducible authorization defect was found. The suite confirmed current-scope enforcement, foreign-workspace denial, role transition behavior, invitation and delegation scope, revocation rollback and browser privilege restrictions. No production SQL or infrastructure change was made.

## Remaining blockers

Hosted Supabase staging and provider-owned default privileges remain unavailable. AWS authenticated deployed transaction evidence remains outstanding. Oracle SSH recovery and restricted ingress remain untested. Public website availability remains **GO**; full production readiness remains **NO-GO**.
