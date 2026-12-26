# Hosted Verification Access Checklist

This checklist requests the minimum access needed for read-only inspection and isolated authorization testing. Do not place secrets, tokens or private keys in this repository or chat.

## Supabase

| Variable/access | Purpose | Minimum permission | Verification |
|---|---|---|---|
| `INSIGHTFLOW_SUPABASE_URL` | Identify the project endpoint | Public project URL only for preflight; catalog access is separate | `python -m scripts.security.hosted.run_preflight --provider supabase --json` |
| Read-only SQL/catalog role | Inspect migrations, RLS, policies, grants and functions | Read-only metadata/catalog access | Run approved catalog queries and capture sanitized output |
| Isolated staging project | Runtime authorization | Create/remove synthetic records only in staging | Run positive/negative role and scope tests with before/after assertions |
| Non-production test identities | JWT and membership behavior | Required test roles only; no production users | Authenticate each role and test revocation/suspension |

## AWS

| Variable/access | Purpose | Minimum permission | Verification |
|---|---|---|---|
| `AWS_REGION` | Select deployed region | Region identifier | Preflight reports configured region |
| `AWS_PROFILE` or temporary credentials | Identify account | Read-only IAM/Lambda/CloudWatch; invoke only approved test target | `aws sts get-caller-identity` and read-only console/API checks |
| Disposable identity/workspace | Authenticated transaction evidence | Application-level test account only | Authorized and denied requests with state assertions |
| CloudWatch read access | Correlate request IDs and errors | Read-only log streams | Capture sanitized request IDs/timestamps |

## Oracle

| Variable/access | Purpose | Minimum permission | Verification |
|---|---|---|---|
| `INSIGHTFLOW_ORACLE_HOST` | Identify approved VM or VPN hostname | Existing approved host only | DNS preflight; no automatic SSH |
| `INSIGHTFLOW_ORACLE_USER` | Select non-root inspection account | Read-only OS/service access, sudo only if separately approved | Run hostname, services, ports, disk and sanitized log checks |
| Existing SSH key/VPN/Oracle Console | Recovery and host inspection | Existing approved path; never commit or send private keys | Confirm login and recovery before any network change |

No provider is considered verified by preflight configuration alone. Production mutations, IAM changes, firewall changes and policy changes require separate explicit approval.
