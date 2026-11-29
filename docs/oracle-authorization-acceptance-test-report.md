# Oracle authorization acceptance fixture recovery v7

Date: 2026-11-29

Branch: `codex/acceptance-fixture-recovery-v7`

Worktree: `D:\OneDrive - Talview\Documents\ChatGPT\InsightFlow 2\data_analysis-v7-acceptance-fixture-recovery`

Starting SHA: `0b211ad9a948bfb7663affa1a038a0fea185227e`

Final SHA: `331378e70952b610ae9282b9f4a882136758da71`

## Fixture repair

The acceptance fixture now removes memberships for all fixed fixture principals before deleting the named acceptance organizations. This prevents a prior local run from leaving a fixture identity attached to another organization and causing `_workspace()` to fall back to multiple active workspace contexts. The seed also asserts that the branch-head principal has exactly one active membership before the real upload begins.

No production authorization or authentication code was changed.

## Verification

- `python -m py_compile tests/integration/test_oracle_authorization_acceptance.py` — PASS.
- `python -m pytest -q tests/test_oracle_authorization_acceptance_guards.py` — 6 passed.
- `git diff --check` — PASS.
- Full acceptance run — BLOCKED before setup: local `127.0.0.1:5432/insightflow_authz_test` rejected the `postgres` password. No 36-observation result is claimed.

The v6 report supplied the historical HTTP 409 reproduction. The v7 evidence file records the environment blocker and does not reuse v6 PASS observations.
