# InsightFlow Cloudflare API Gateway

The `insightflow-api` Worker forwards the existing FastAPI backend through the
Cloudflare Tunnel using the Workers VPC binding declared in `wrangler.toml`.

Cloudflare build settings copy the Worker source to the exact entry-point name
(`insightflow-api.js`) and copy `wrangler.toml` into the build root before
running Wrangler. Build watch paths are restricted
to `deploy/cloudflare/**`, so FastAPI-only changes do not trigger Worker
previews. Preview builds use `wrangler preview` with the explicit `previews`
configuration in `wrangler.toml`; this is separate from production deployment.
The preview build command is:

```sh
cp deploy/cloudflare/insightflow-api.js insightflow-api.js && cp deploy/cloudflare/wrangler.toml wrangler.toml
```

It must copy `wrangler.toml` before invoking Wrangler.

## VPC destination verification

`ORACLE_VPC` is configured as a VPC Network binding to the Cloudflare Tunnel.
For a VPC Network, the host and port in `env.ORACLE_VPC.fetch()` select the
destination reached through the tunnel. The current Worker uses
`http://127.0.0.1:8000`; this is valid only if the tunnel's private routing
configuration explicitly maps that loopback destination to the Oracle
Uvicorn service. The repository does not contain that private route, so this
target is **not verified** from source alone.

Before any Worker deployment, the owner must verify from the Cloudflare Tunnel
and Oracle network configuration:

1. The tunnel is connected to the intended Oracle VM/network.
2. The configured route reaches the backend host and port used by Uvicorn.
3. The service is reachable through that route without exposing port 8000 to
   the public Internet.
4. A candidate-only preview request reaches the intended service and returns
   the expected health response.

If the route does not map `127.0.0.1:8000`, replace it only with the
owner-verified private IP or hostname and port; do not guess a destination or
change the tunnel binding as a workaround.

Reference: <https://developers.cloudflare.com/workers-vpc/api/>.

The production branch should be set to `main` only after this gateway source
is available on `main`. The existing production Worker, VPC binding, tunnel,
and public URL must remain unchanged until an independently approved Worker
deployment.
