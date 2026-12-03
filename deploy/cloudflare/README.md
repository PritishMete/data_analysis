# InsightFlow Cloudflare API Gateway

The `insightflow-api` Worker forwards the existing FastAPI backend through the
Cloudflare Tunnel using the Workers VPC binding declared in `wrangler.toml`.

The repository-root `wrangler.toml` points directly to the checked-in
`deploy/cloudflare/insightflow-api.js` entrypoint, so Wrangler can resolve the
source without a generated `worker.js`. The directory-local configuration
also resolves the same source relative to `deploy/cloudflare/`.

For a non-publishing build check, use `npx wrangler deploy --dry-run` from the
repository root, or pass `--config deploy/cloudflare/wrangler.toml`. Existing
Cloudflare build commands that copy the directory-local configuration and
`insightflow-api.js` together into the build root remain compatible. Do not
copy only the configuration: its entrypoint must resolve in that directory.

Build watch paths are restricted to `deploy/cloudflare/**`, so FastAPI-only
changes do not trigger Worker previews. Preview builds are separate from
production deployment; verify the external Workers Builds check for the
exact commit. A local dry run does not certify a remote preview or VPC access.

The production branch should be set to `main` only after this gateway source
is available on `main`. The existing production Worker, VPC binding, tunnel,
and public URL must remain unchanged until an independently approved Worker
deployment.
