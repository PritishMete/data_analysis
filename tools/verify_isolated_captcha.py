"""Exercise Supabase Auth with Cloudflare's official dummy verification.

Only a disposable loopback stack is supported. This is provider-contract
testing, not a real managed widget, Google OAuth, or production acceptance.
No raw responses, credentials, or tokens are logged.
"""
import json
import secrets
import sys
from pathlib import Path
from urllib.error import HTTPError
from urllib.parse import urlsplit
from urllib.request import (
    HTTPRedirectHandler, ProxyHandler, Request, build_opener,
)


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def main():
    if len(sys.argv) != 3 or sys.argv[2] not in {"pass", "reject", "spent"}:
        raise SystemExit("Usage: verify_isolated_captcha.py <status-json> <case>")
    mode = sys.argv[2]
    config = json.loads(Path(sys.argv[1]).read_text(encoding="utf-8"))
    origin = config.get("API_URL") or config.get("api_url")
    if not isinstance(origin, str):
        raise SystemExit("Disposable API URL is missing")
    parsed = urlsplit(origin)
    if ((parsed.scheme, parsed.hostname, parsed.port) not in {
            ("http", "127.0.0.1", 54321), ("http", "localhost", 54321)
        } or parsed.username or parsed.password or parsed.path not in {"", "/"}
            or parsed.query or parsed.fragment):
        raise SystemExit("Refusing to use any non-disposable API origin")
    # No external redirects or proxy settings can affect these calls.
    origin = "http://127.0.0.1:54321/auth/v1"
    key = (config.get("ANON_KEY") or config.get("PUBLISHABLE_KEY")
           or config.get("anon_key") or config.get("publishable_key"))
    if not isinstance(key, str) or not key:
        raise SystemExit("Disposable public key is missing")
    opener = build_opener(ProxyHandler({}), NoRedirect())
    email = f"captcha-{secrets.token_hex(8)}@example.com"
    password = secrets.token_urlsafe(32)
    credentials = {"email": email, "password": password}
    dummy = "XXXX.DUMMY.TOKEN.XXXX"
    invalid = "invalid-provider-test-token"
    headers = {"apikey": key, "Content-Type": "application/json"}
    if len(key.split(".")) == 3:
        headers["Authorization"] = "Bearer " + key

    def call(path, body, token=None):
        payload = dict(body)
        if token is not None:
            payload["gotrue_meta_security"] = {"captcha_token": token}
        req = Request(origin + path, data=json.dumps(payload).encode(),
                      headers=headers, method="POST")
        try:
            with opener.open(req, timeout=30) as response:
                return response.status, json.loads(response.read() or b"{}")
        except HTTPError as error:
            try:
                data = json.loads(error.read() or b"{}")
            except (ValueError, UnicodeError):
                data = {}
            return error.code, data

    def deny(label, path, body, token=None):
        status, result = call(path, body, token)
        if status != 400 or (result.get("error_code") or result.get("code")) != "captcha_failed":
            raise AssertionError(f"{label}: expected CAPTCHA rejection, got HTTP {status}")
        print(f"PASS: {label} (HTTP {status}, captcha_failed)")

    def accept(label, path, body, token, *, session=False):
        status, result = call(path, body, token)
        if not 200 <= status < 300:
            raise AssertionError(f"{label}: expected success, got HTTP {status}")
        if session and not isinstance(result.get("access_token"), str):
            raise AssertionError(f"{label}: no session returned")
        print(f"PASS: {label} (HTTP {status})")

    deny("signup without token", "/signup", credentials)
    if mode == "pass":
        accept("signup verified dummy token", "/signup", credentials, dummy, session=True)
        deny("password login without token", "/token?grant_type=password", credentials)
        accept("password login verified dummy token", "/token?grant_type=password", credentials, dummy, session=True)
        deny("recovery without token", "/recover", {"email": email})
        accept("recovery verified dummy token", "/recover", {"email": email}, dummy)
    else:
        # The pass test secret accepts any nonempty token. Exercise invalid
        # token rejection against the always-fail provider configuration.
        if mode == "reject":
            deny("signup invalid token", "/signup", credentials, invalid)
            deny("password login invalid token", "/token?grant_type=password", credentials, invalid)
        # Simulated provider errors are not proof of genuine token replay.
        deny(f"signup provider {mode}", "/signup", credentials, dummy)
        deny(f"password login provider {mode}", "/token?grant_type=password", credentials, dummy)
        deny(f"recovery provider {mode}", "/recover", {"email": email}, dummy)
    print("PASS: isolated provider-contract checks; no production access")


if __name__ == "__main__":
    main()
