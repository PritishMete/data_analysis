# Oracle VM deployment

These files are deployment templates, not a substitute for a verified
production rollout. Do not assume the target VM uses Ubuntu or Oracle Linux.
Identify the exact Oracle instance and operating system first by following
[VERIFY_ORACLE_VM.md](./VERIFY_ORACLE_VM.md). The intended target VM's OS has
not yet been independently confirmed.

## Before deployment

1. Confirm the intended Oracle instance identity, region, shape, OS release,
   network configuration, and billing/Always Free eligibility in the Oracle
   Console. Do not infer Always Free eligibility from a VM shape or boot volume.
2. Run the read-only checks in `VERIFY_ORACLE_VM.md`. Record the OS family and
   version before selecting package-manager commands or installation steps.
3. Use only installation instructions that match the verified OS release.
   This repository intentionally does not prescribe an OS-specific package
   installation sequence until the target OS is confirmed.
4. Create a dedicated `insightflow` service account and
   `/opt/data_analysis` deployment directory.
5. Clone the private repository using the read-only GitHub deploy key.
6. Create `/etc/insightflow/insightflow.env` with production values. Do not
   commit this file.
7. Create the virtual environment and install `requirements.txt` using the
   verified OS's supported Python tooling.
8. Copy `insightflow.service.example` to
   `/etc/systemd/system/insightflow.service`, then enable it.
9. Place Nginx or Caddy in front of Uvicorn and issue an HTTPS certificate for
   the owner-approved API hostname.
10. Permit only SSH from a trusted source and HTTPS from the Internet. Do not
    expose port 8000.

## Local service verification

After installation, verify the service locally on the VM before testing the
Cloudflare route:

```bash
sudo systemctl enable --now insightflow.service
sudo systemctl is-active --quiet insightflow.service
curl --fail --silent --show-error http://127.0.0.1:8000/health
sudo journalctl -u insightflow.service --since "15 minutes ago" --no-pager
```

The Uvicorn listener must remain loopback-only. The reverse proxy is the only
public HTTPS entry point. A failed restart must leave the previous verified
release available for rollback; do not treat a systemd restart as proof that
the Cloudflare VPC route reaches this VM.

## Required environment values

Use the repository's `.env.example` as the variable inventory. At minimum,
configure the Supabase/database values, production environment mode, and
`INSIGHTFLOW_CORS_ORIGINS` with the exact Cloudflare Pages origin
(`https://insightflow-3e8.pages.dev`). Keep secrets server-side.

## Verification gate

Before changing the Pages build repository variable, verify:

```bash
curl --fail --silent --show-error https://api.example.com/health
```

Then test authenticated organization membership, tenant authorization, dataset
upload limits, and an ordinary analysis request over HTTPS. Set
`INSIGHTFLOW_BACKEND_URL` to the verified HTTPS origin only after those checks
pass.

## Rollback readiness

Keep the previous verified Oracle release identifier and its service
configuration available. For an application rollback, stop the rollout,
restore the previous release through the approved deployment procedure, then
verify the local health endpoint, reverse-proxy HTTPS response, authentication,
authorization, and a disposable upload/download flow. Render remains a legacy
rollback option only while it is independently maintained; it is not the
normal website backend.
