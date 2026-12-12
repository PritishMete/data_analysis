# InsightFlow Deployment

## AWS Lambda backend

Build the production commit with `docker buildx build --platform linux/amd64 --provenance=false --build-arg BUILD_GIT_SHA=<commit> --load -t insightflow-backend:<commit> .`. Push the image to the existing ECR repository and update the `insightflow-backend` Lambda function by image digest.

Configure database and authentication credentials in Lambda. After deployment, verify `/health` and run the production backend smoke workflow from the deployed commit.

## Oracle Cloud VM backend

The backend can run on the Ubuntu Oracle VM without an application-code change. Run the same entry point behind an HTTPS reverse proxy:

`uvicorn main:app --host 127.0.0.1 --port 8000`

Use the templates in `deploy/oracle/` for the systemd service and deployment starting point. Keep Supabase as the authentication and database provider. Store production values in the VM environment or a protected secrets file; never commit them.

Use the Lambda Function URL for GitHub's `INSIGHTFLOW_BACKEND_URL` repository variable and the admin Cloudflare Pages production variable `INSIGHTFLOW_ADMIN_API`.

## GitHub Pages Flutter Web

`.github/workflows/flutter-web-pages.yml` installs Flutter, runs bridge/auth/onboarding tests, analyzes changed auth files, validates required build configuration, builds with `/data_analysis/` base href, stamps the commit and OAuth client metadata, creates `404.html`, publishes `gh-pages`, deploys Pages, and verifies the live index, bundle, and fallback.

## Required release process

1. Work from a reviewed branch and PR.
2. Run relevant focused tests and required GitHub checks.
3. Review migration and secret/configuration impact.
4. Obtain explicit deployment approval.
5. Deploy the verified commit through the configured provider workflow.
6. Verify the deployed commit, `/health`, logs, auth boundary, and critical user flow.
7. Record result and rollback target in `memory.md`.

## Migrations

Use versioned files in `migrations/` and the repository migration runner. Review ordering, idempotency, RLS, grants, indexes, and rollback/forward strategy. Never run ad hoc production SQL as a substitute for a reviewed migration.

## Rollback

Redeploy the last independently verified commit through Render, the Oracle VM, or the Pages workflow. Application rollback and database rollback are separate decisions; do not assume reverting code safely reverses schema changes.

## Health and incident handling

Verify `/health`, service status, deployment logs, and expected build identity. On failure, stop rollout, preserve logs without exposing secrets, return to the last verified commit, and document the incident and follow-up.

## Verification boundary

Repository configuration proves intended commands, not that a deployment is live. Live status must be verified from Render/GitHub provider results for the specific commit.

### Oracle notification email unsubscribe

Migration `0048_email_notification_opt_outs.sql` stores account-scoped opt-outs for optional Oracle notification emails. The public link opens a confirmation page. A confirmed request stops future optional notifications across workspaces for that account. The unsubscribe endpoint does not require login or change workspace roles. Supabase Auth invitation, confirmation, and recovery emails use their existing flows.

Apply the migration through the reviewed authorization migration workflow before deploying the backend. Publish the Cloudflare API Worker from the same change so the confirmation form can reach Lambda. Configure these Lambda variables through the environment or secrets store:

- `INSIGHTFLOW_EMAIL_UNSUBSCRIBE_ORIGIN` is the public HTTPS API origin, for example `https://insightflow-api.jaiphotoshoot.workers.dev`.
- `INSIGHTFLOW_EMAIL_UNSUBSCRIBE_SECRET` is a dedicated, randomly generated signing secret of at least 32 bytes. Share the same value across backend instances. Rotating this secret invalidates prior links while preserving saved opt-outs.

With Oracle email enabled, an unavailable opt-out table or missing unsubscribe configuration suppresses optional email. The invitation record can still be created. A production smoke test should check the confirmation page, confirm the opt-out for a designated test account, and verify that the next optional notification is skipped.
