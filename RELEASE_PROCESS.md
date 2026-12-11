# InsightFlow release and deployment process

## Canonical production architecture

The production API runs on AWS Lambda as `insightflow-backend`. The Cloudflare
API Worker forwards requests to its Function URL. Cloudflare Pages hosts the
Flutter frontend and the admin portal. Both builds use the Lambda API origin.
Oracle stores datasets and Supabase provides authentication and PostgreSQL.

The Flutter GitHub Pages workflow also publishes the repository's `gh-pages`
bundle. The production source branch is `main`.

## Required validation before a release

1. Open a pull request targeting `main` and review the complete diff.
2. Record the exact PR head SHA before validation. Require the following
   applicable GitHub Actions validation jobs to complete successfully for the
   current PR revision. For `pull_request` workflows that use the default
   `actions/checkout` ref, GitHub checks out the PR's synthetic merge ref; verify
   that the checks belong to the current PR revision and rerun after any head
   SHA change. Do not assume those jobs tested the head commit object directly:
   - Backend regression shards 1/4 through 4/4.
   - `backend-foundation-tests`.
   - `flutter-web-tests` when Flutter web validation is in scope.
   - `authorization-postgres-integration`.
   - `postgres-security-integration` (the disposable PostgreSQL dataset
     security integration covering grant revocation, concurrent approval,
     and transactional publication).
   - `Managed dataset backend regression tests` and
     `Management Cell Flutter regression tests` when their paths or behavior
     are in scope.
   - `postgres-handoff` for Excel authentication PostgreSQL integration when
     Excel authentication changes are in scope.
   - `query-history-tests`, `detail-upload-tests`, and
     `context-state-tests` when their corresponding backend areas are in
     scope.
3. Confirm the `Security scanning` workflow succeeds, including
   `Gitleaks full-history secret scan`, `Python dependency audit`, and
   `OSV dependency scan`.
4. The `Management Cell Responsive UI CI` workflow is path-filtered and is
   required when Flutter application files or that workflow change. Do not
   configure a path-filtered job as an unconditional required check if GitHub
   will leave it pending on unrelated changes.
5. Confirm the `Excel Auth PostgreSQL Integration` and
   `Management Cell Validation` workflows pass when their paths or behavior
   are in scope.
6. Review the complete diff and confirm that Managers can submit only with an
   active branch-specific grant. Only a Branch Head assigned to that same
   branch may approve or reject; only an approved proposal may publish to the
   official dataset. Do not grant Managers direct write access to the
   original dataset.
7. Keep production database migrations manual. The
   `InsightFlow Production Authz Migrations` workflow is dispatched explicitly
   from `main`; it is not triggered by every push. The operator must also set
   `confirm_production_migration` to true for the job to run. Do not dispatch
   it for a release unless a production migration has separately been reviewed
   and approved.
8. Build and deploy the reviewed `main` commit to Lambda. Verify the deployed
   SHA, service status, health response, and database readiness.

### Supabase Preview check: expected skip on this Free project

The Supabase organization is on the Free plan and the connected project has
only its persistent `main` branch. The Supabase Preview check's own output
reports that creating a new preview branch per PR is disabled. The check is
therefore skipped because per-PR preview creation is unavailable in this
configuration; it is not a passing test. Supabase documents isolated Preview
Branching as a Pro-plan capability, so this release does not enable preview
branching or incur additional subscription or compute costs.

A skipped Supabase Preview check is not a pass and must never be represented
as one. Under the project's Free-plan and no-cost constraint, it is excluded
from the required release gate. The approved database verification mechanism
is the disposable PostgreSQL integration jobs in GitHub Actions, which must
pass on the exact PR head SHA. Do not create or upgrade a Supabase preview
environment to make this check green. If the project plan or integration
configuration changes, revisit this exception before making Preview a
required check.

## GitHub main branch enforcement

The `main` branch must have an active repository ruleset that:

- Targets `main` and is in Active enforcement mode.
- Requires changes to be proposed through pull requests.
- Requires the applicable, consistently running GitHub Actions checks above.
- Requires the branch to be up to date before merging where supported.
- Blocks force pushes and branch deletion.
- Has no bypass actors and requires zero human approvals for this
  single-maintainer repository.

Check the production Cloudflare deployment for changes affecting Pages or
the API Worker. The Supabase Preview check remains optional while the
documented Free-plan limitation applies.

## Production safety

- Never use a production database in CI; CI provisions disposable PostgreSQL.
- Never put production connection strings or secrets in source files or logs.
- Do not run production migrations, change production Auth configuration, or
  deploy automatically as a side effect of a feature-branch push.
- Do not activate the Supabase Auth Hook as part of this release.
- Do not claim an authentication protection is active unless its live
  production configuration has been independently verified.
- Verify the exact Lambda build SHA after deployment and run the production
  backend smoke workflow.
- A documentation-only change does not require a production deployment.
