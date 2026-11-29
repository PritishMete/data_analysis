# InsightFlow v8 PostgreSQL authorization acceptance

- Branch: `codex/acceptance-postgres-recovery-v8`
- Database: loopback PostgreSQL 16 on `127.0.0.1:55432`, `insightflow_authz_test`
- Observations: 13/36 required observations passed; 13 were recorded before the bounded run stopped
- Result: **BLOCKED**
- Teardown: ports 55432/55433 closed; disposable cluster removed: `True`
- Blocker: the acceptance suite exceeded the 45-second bound after partial real-stack results; no full 36-observation claim is made

Evidence is generated from the test run in `oracle-authorization-acceptance-evidence.json`; credentials are not recorded.
