# Oracle authorization acceptance retest v5

Status: PREPARED — awaiting Agent D SHA

Branch: `codex/oracle-authorization-acceptance-retest-v5`

Starting SHA: `5959010d026fee59a254338b7aec018278931797`

The acceptance harness is prepared to test the exact Agent D SHA against the
same disposable local PostgreSQL 16 loopback target used by the acceptance
contract. It will not contact production, QA, a remote database, or remote
configuration.

Preparation changes are limited to the acceptance test and this report:

- token expectations are `unverified=401`, `invalid=401`, `expired=403`;
- denial checks remain strict and require sanitized responses;
- the artificial `owner_download` blocker and xfail-success paths are removed;
- the authorized download uses the real ASGI application with a finite
  `http.request` followed by `http.disconnect`, exercising replay,
  disconnect, and streamed response completion;
- the final run will record all 36 observations as explicit PASS, FAIL, or
  BLOCKED, with JSON and Markdown generated from the same observed evidence.

No acceptance execution has been performed yet. Awaiting Agent D's exact SHA.
