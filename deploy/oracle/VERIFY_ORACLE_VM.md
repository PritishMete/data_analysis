# Oracle VM verification runbook

This runbook is read-only by default. Run it on the intended Oracle VM during
an owner-approved verification window. It does not print environment-file
contents, credentials, tokens, or application request data.

Replace `<API_HOSTNAME>` with the owner-approved public API hostname. Do not
replace it with a secret or an unverified private address.

## 1. VM identity and operating system

```bash
hostnamectl
cat /etc/os-release
systemd-detect-virt || true
date -u
```

Record the VM identity, OS version, virtualization result, and UTC timestamp.
Compare the identity with the intended Oracle instance before continuing.

## 2. Service account and release layout

```bash
getent passwd insightflow
stat -c '%U:%G %a %n' /opt/data_analysis /etc/insightflow/insightflow.env
readlink -f /opt/data_analysis/current 2>/dev/null || true
find /opt/data_analysis/releases -mindepth 1 -maxdepth 1 -type d -printf '%f\n' 2>/dev/null | sort -V
```

Do not print `/etc/insightflow/insightflow.env`. Confirm that the service
account owns the application files and that at least one previous verified
release is available for rollback.

## 3. systemd and loopback listener

```bash
sudo systemctl is-enabled insightflow.service
sudo systemctl is-active insightflow.service
sudo systemctl show insightflow.service \
  --property=User,Group,WorkingDirectory,ExecStart,Restart,RestartUSec
sudo ss -ltnp | grep -E '127\.0\.0\.1:8000|0\.0\.0\.0:8000|\[::\]:8000' || true
```

Expected result: the service is enabled and active, runs as `insightflow`, and
Uvicorn listens only on `127.0.0.1:8000`. Any public or wildcard listener on
port 8000 is a release blocker.

## 4. Local and reverse-proxy health

```bash
curl --fail --silent --show-error --max-time 10 \
  http://127.0.0.1:8000/health
curl --fail --silent --show-error --max-time 15 \
  --proto '=https' --tlsv1.2 \
  https://<API_HOSTNAME>/health
```

Record the status, response body classification, certificate hostname, and
UTC timestamp separately. Local health proves only that FastAPI is running;
public HTTPS health additionally exercises the reverse proxy and does not by
itself prove the Cloudflare VPC route.

## 5. Sanitized service logs

```bash
sudo journalctl -u insightflow.service --since '15 minutes ago' --no-pager \
  | sed -E \
      -e 's/(Authorization: Bearer )[A-Za-z0-9._~-]+/\1[REDACTED]/g' \
      -e 's/((password|secret|token|api[_-]?key|credential)[=:][[:space:]]*)[^[:space:]]+/\1[REDACTED]/gi'
```

Stop and escalate if logs contain credentials, access tokens, or customer
dataset content. Do not attach raw logs to tickets or commits.

## 6. Firewall and rollback evidence

```bash
sudo ufw status verbose 2>/dev/null || true
sudo nft list ruleset 2>/dev/null | grep -E '8000|443|22' || true
readlink -f /opt/data_analysis/current 2>/dev/null || true
find /opt/data_analysis/releases -mindepth 1 -maxdepth 1 -type d \
  -printf '%TY-%Tm-%TdT%TH:%TM:%TS %f\n' 2>/dev/null | sort -r
```

Confirm HTTPS is allowed as intended, port 8000 is not publicly allowed, and
the previous verified release is identifiable. Do not change firewall rules or
switch releases during this read-only procedure.

## Optional maintenance-window restart check

Only after owner approval for a maintenance-window action:

```bash
sudo systemctl restart insightflow.service
sudo systemctl is-active --quiet insightflow.service
curl --fail --silent --show-error --max-time 10 \
  http://127.0.0.1:8000/health
```

Record the restart timestamp and result. This tests local service recovery; it
does not verify Cloudflare routing. Never use a restart as a substitute for a
controlled public acceptance test.
