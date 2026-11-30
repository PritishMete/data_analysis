# InsightFlow v10 PostgreSQL authorization acceptance

- Branch: `codex/acceptance-cleanup-recovery-v10`
- Database: loopback PostgreSQL 16 on `127.0.0.1:55432`, `insightflow_authz_test`
- Observations: 13/36 required observations passed; 13/36 were recorded
- Result: **BLOCKED**
- Teardown after interruption: ports 55432/55433 closed: `True`; disposable cluster removed: `True`
- Blocker: user-requested early stop after 13 observations; no complete 36-observation acceptance claim

Evidence is generated from the test run in `oracle-authorization-acceptance-evidence.json`; credentials are not recorded.
