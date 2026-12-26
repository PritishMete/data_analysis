"""Run from the repository root using python tools/local_session_check.py.

Requires local Docker and the backend test environment. Creates isolated, disposable
PostgreSQL and Supabase Auth containers. No hosted project or credentials needed.
"""
import os
import secrets
import subprocess
import sys
import time
from contextlib import ExitStack
from pathlib import Path

PG = "postgres@sha256:84962f84a57fd2e6333de040999ad81cb6497e10bbf428579955fec06c5db325"
AUTH = "supabase/gotrue@sha256:1f378d415f670d59c7c2e52e244da6f0d486321998c6a6485e109efaeaba51ac"


def docker(*args, env=None):
    result = subprocess.run(["docker", *args], capture_output=True, text=True, env=env)
    if result.returncode:
        raise RuntimeError(f"Docker {args[0]} failed")
    return result.stdout.strip()


def wait_for(check):
    for _ in range(60):
        try:
            if check():
                return
        except (RuntimeError, OSError):
            pass
        time.sleep(1)
    raise RuntimeError("Local fixture did not become ready")


def run():
    import urllib.request
    if not docker("context", "inspect", "--format", "{{.Endpoints.docker.Host}}").startswith(("npipe://", "unix://")) or os.getenv("DOCKER_HOST"):
        raise RuntimeError("A local Docker context is required")
    network = "if-check-" + secrets.token_hex(6)
    pw = secrets.token_hex(24)
    with ExitStack() as cleanup:
        docker("network", "create", network)
        cleanup.callback(docker, "network", "rm", network)

        def launch(name, image, port, variables):
            args = [arg for key in variables for arg in ("-e", key)]
            identifier = docker("run", "-d", "--log-driver=none", "--network", network,
                                "--network-alias", name, "-p", f"127.0.0.1::{port}",
                                *args, image, env={**os.environ, **variables})
            cleanup.callback(docker, "rm", "-fv", identifier)
            return identifier, int(docker("port", identifier, f"{port}/tcp").split(":")[-1])

        db, port = launch("db", PG, 5432, {
            "POSTGRES_PASSWORD": pw, "POSTGRES_DB": "insightflow_authz_test",
        })
        wait_for(lambda: "accepting connections" in docker(
            "exec", db, "pg_isready", "-h", "127.0.0.1", "-U", "postgres"))
        docker("exec", db, "psql", "-U", "postgres", "-d", "postgres",
               "-v", "ON_ERROR_STOP=1", "-c", "CREATE SCHEMA auth; ALTER ROLE postgres IN DATABASE postgres SET search_path TO auth, public")
        auth_id, auth_port = launch("auth", AUTH, 9999, {
            "GOTRUE_API_HOST": "0.0.0.0", "GOTRUE_API_PORT": "9999",
            "API_EXTERNAL_URL": "http://127.0.0.1:9999",
            "GOTRUE_SITE_URL": "http://127.0.0.1:9999",
            "GOTRUE_DB_DRIVER": "postgres",
            "GOTRUE_DB_DATABASE_URL": f"postgres://postgres:{pw}@db:5432/postgres?sslmode=disable",
            "GOTRUE_JWT_SECRET": secrets.token_hex(40),
            "GOTRUE_JWT_AUD": "authenticated",
            "GOTRUE_EXTERNAL_EMAIL_ENABLED": "true", "GOTRUE_MAILER_AUTOCONFIRM": "true",
            "GOTRUE_SECURITY_REFRESH_TOKEN_ROTATION_ENABLED": "true",
        })
        origin = f"http://127.0.0.1:{auth_port}"
        def health():
            if docker("inspect", "--format", "{{.State.Status}}", auth_id) == "exited":
                raise ValueError("Auth stopped")
            return urllib.request.urlopen(origin + "/health", timeout=2).status == 200
        wait_for(health)
        # The existing disposable test fixture owns ONLY the second database.
        env = {**os.environ, "IF_DISPOSABLE_AUTH_CHECK": "1", "NO_PROXY": "127.0.0.1,localhost",
               "INSIGHTFLOW_ENV": "test", "AUTHN_PROVIDER_MODE": "supabase",
               "AUTHZ_PERSISTENCE_PROVIDER": "supabase", "SUPABASE_URL": origin,
               "SUPABASE_PUBLISHABLE_KEY": "local-only", "DATABASE_URL": "",
               "AUTHZ_TEST_DATABASE_URL":
                   f"postgresql+psycopg://postgres:{pw}@127.0.0.1:{port}/insightflow_authz_test"}
        # Separate local PostgreSQL 17 rehearsal exercises MAINTAIN and restores ACLs.
        acl = subprocess.run([sys.executable, "-m", "pytest", "-q", "--tb=no",
                              "tests/test_authz_assignment_index_postgres.py",
                              "-k", "reviewed_browser_acl_roundtrip"], env=env,
                             capture_output=True, text=True, timeout=180)
        if acl.returncode or "1 passed" not in acl.stdout:
            raise RuntimeError("Local ACL roundtrip failed")
        print("CHECK local ACL roundtrip passed")
        result = subprocess.run([sys.executable, "-m", "pytest", "-q", "-s", "--tb=no",
                                 "tools/local_session_case.py"], env=env, capture_output=True,
                                text=True, timeout=600)
        for line in result.stdout.splitlines():
            if line.startswith("CHECK "):
                print(line)
        if result.returncode:
            raise RuntimeError("Session check failed. See the last completed checkpoint.")


if __name__ == "__main__":
    if not Path("tests/test_authz_assignment_index_postgres.py").is_file():
        raise SystemExit("Run from repository root")
    run()
    print("Disposable resources removed")
