# InsightFlow Cloudflare API Gateway

The `insightflow-api` Worker forwards the existing FastAPI backend through the
Cloudflare Tunnel using the Workers VPC binding declared in `wrangler.toml`.

The checked-in gateway implementation is `deploy/cloudflare/insightflow-api.js`.
The repository-root `wrangler.toml` resolves it directly. The directory-local
configuration uses `worker.js`, a thin re-export of the same implementation.

Cloudflare Workers Builds uses this staging command from the repository root:

```sh
cp deploy/cloudflare/insightflow-api.js worker.js && cp deploy/cloudflare/wrangler.toml wrangler.toml
```

The copied configuration declares `main = "worker.js"`, matching the staged
filename. This prevents Wrangler from searching for a nonexistent root-level
`insightflow-api.js`. The directory-local `worker.js` also allows a standalone
build without staging or copying files. Both configurations keep the same
production binding and Worker name.

For a non-publishing build check, run `npx wrangler deploy --dry-run` from the
repository root, or pass `--config deploy/cloudflare/wrangler.toml`. The actual
Cloudflare Preview command remains `npx wrangler preview`.

Build watch paths are restricted to `deploy/cloudflare/**`, so FastAPI-only
changes do not trigger Worker previews. Preview builds are separate from
production deployment; verify the external Workers Builds check for the
exact commit. A local dry run does not certify a remote preview or VPC access.

The production branch should be set to `main` only after this gateway source
is available on `main`. The existing production Worker, VPC binding, tunnel,
and public URL must remain unchanged until an independently approved Worker
deployment.
