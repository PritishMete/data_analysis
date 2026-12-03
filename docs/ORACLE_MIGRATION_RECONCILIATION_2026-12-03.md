# Oracle migration reconciliation status — 2026-12-03

Read this update before relying on the older November checklist or acceptance matrix. Those documents retain historical evidence, not current production approval.

## Verified starting snapshot

- Production `main`: `59f7280fe56097d555497a26f48ba954b7897f62`; public Flutter Pages production still selects the Render backend.
- Oracle integration PR #159: draft, unmerged. Audited starting head `442611bb75f0628228cc223a545da956a00a8e71`. Relative to the above main, compare reported **111 ahead, 52 behind**, with mergeability state **dirty**.
- On that audited head, all seven PR workflows succeeded (runs 46405761406, 46405761435, 46405761534, 46405761571, 46405761383, 46405761423, 46405761709). Check records showed 21 success and Supabase Preview skipped. These results apply to that head, not to later reconciled commits.
- Prior disposable PostgreSQL authorization report documents 36/36 passing observations; it is not live Oracle acceptance.
- The artifact trigger now runs on every push to `codex/v12-integration`. Its uploaded output is intentionally non-publishing, uses placeholder auth configuration, audits Oracle origin/Render exclusion and records the exact source SHA. It will rerun after candidate reconciliation. No new artifact pass is asserted here.
- No exact current live Oracle identity, VPC route trace, full authenticated live acceptance, owner billing/Always Free proof, or cutover approval has been supplied.

## Reconciliation: 14 overlapping paths

Compared both branch trees against common ancestor `6cc83a251c4ac4d008fcd6b21f2fbfb1a11640c5`. This is a path overlap inventory, not a claim that every file has a textual merge conflict. Resolve each file against current main and candidate, preserving both sets of requirements.

- `.github/workflows/flutter-web-pages.yml`
- `.github/workflows/insightflow-backend-ci.yml`
- `apps/flutter_app/lib/core/auth/authenticated_http.dart`
- `apps/flutter_app/lib/core/auth/excel_auth_diagnostics.dart`
- `apps/flutter_app/lib/core/auth/oauth_callback_cleanup_logic.dart`
- `apps/flutter_app/lib/core/auth/supabase_auth_service.dart`
- `apps/flutter_app/lib/features/auth/managed_dataset_access_workspace.dart`
- `apps/flutter_app/lib/features/auth/sign_in_screen.dart`
- `apps/flutter_app/lib/features/pipelines/widgets/source_router.dart`
- `apps/flutter_app/test/management_shell_contract_test.dart`
- `apps/flutter_app/test/onboarding_auth_flow_contract_test.dart`
- `apps/flutter_app/test/profile_onboarding_contract_test.dart`
- `deploy/cloudflare/README.md`
- `deploy/cloudflare/wrangler.toml`

Preserve the latest split-screen auth design, cancellation/session logic, build identity, current authorization safeguards and Worker staging-entrypoint fix from main. Preserve the Oracle origin, authenticated/privacy-aware transport, lifecycle/streaming and acceptance contracts from the migration candidate. CAPTCHA PR #183 is separate and inactive; reconcile it only after its own staging/provider gates pass. Do not merge multiple obsolete overlapping migration drafts independently.

## Remaining release gates

1. Reconcile PR #159 with latest main. Review complete diff, especially the overlaps; confirm zero commits behind and clean mergeability. Rerun all applicable exact-SHA CI, Pages preview and Worker checks and verify the exact-SHA non-publishing artifact.
2. Prove intended Oracle VM/service/OS, loopback-only listener, reverse proxy, firewall, tunnel, and correlated Worker VPC routing to FastAPI. Confirm billing/Always Free in the account without provisioning paid resources.
3. Complete owner-controlled disposable authenticated acceptance (CORS, token states, tenant isolation, upload/download/streaming/cancellation, analysis, safe logs and no Render fallback). Test rollback readiness.
4. Obtain explicit owner approval for production cutover and verified target release. Do not change production Worker routing, VPC binding, credentials, database, or Pages origin before approval.
5. After approval, publish the exact verified candidate, verify Worker and Pages versions and canonical site traffic, repeat live acceptance, and keep Render available as rollback.
6. After the agreed observation period, seek separate approval for retirement of Render. The main public website scope does not automatically migrate the admin portal or other independent Render services.

The repository work is not proof of live migration. No production deployment, VM, account, database, routing, or billing changes were made by this documentation/CI update.
