"""Exercise Supabase Auth with Cloudflare's official dummy verification.

Only a disposable loopback stack is supported. This is provider-contract
testing, not a real managed widget, Google OAuth, or production acceptance.
No raw responses, credentials, or tokens are logged.
"""
import json
import secrets
import sys
import time
from html.parser import HTMLParser
from pathlib import Path
from urllib.error import HTTPError, URLError
from urllib.parse import parse_qs, quote, urlsplit
from urllib.request import (
    HTTPRedirectHandler, ProxyHandler, Request, build_opener,
)


class NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


class ConfirmationLinks(HTMLParser):
    def __init__(self):
        super().__init__(convert_charrefs=True)
        self.links = []

    def handle_starttag(self, tag, attrs):
        if tag == "a":
            self.links.extend(v for k, v in attrs if k == "href" and isinstance(v, str))


def captured_confirmation(opener, email, excluded=()):
    """Read only the disposable runner's Mailpit HTTP API; never send email."""
    mailpit = "http://127.0.0.1:54324/api/v1"

    def read_json(path):
        with opener.open(mailpit + path, timeout=5) as response:
            return json.load(response)

    deadline = time.monotonic() + 30
    while time.monotonic() < deadline:
        try:
            messages = read_json("/messages").get("messages", [])
            for message in messages:
                if not any(addr.get("Address", "").lower() == email.lower()
                           for addr in message.get("To", [])):
                    continue
                message_id = message.get("ID")
                if not message_id or message_id in excluded:
                    continue
                detail = read_json("/message/" + quote(message_id, safe=""))
                parser = ConfirmationLinks()
                parser.feed(detail.get("HTML", "") or "")
                for link in parser.links:
                    parsed = urlsplit(link)
                    if ((parsed.scheme, parsed.hostname, parsed.port) not in {
                            ("http", "localhost", 54321), ("http", "127.0.0.1", 54321)
                        } or parsed.username or parsed.password
                            or parsed.path != "/auth/v1/verify" or parsed.fragment):
                        continue
                    query = parse_qs(parsed.query)
                    if (query.get("type") in (["signup"], ["email"])
                            and len(query.get("token", [])) == 1):
                        return message_id, "http://127.0.0.1:54321/auth/v1/verify?" + parsed.query
        except (OSError, URLError, ValueError, TypeError):
            pass
        time.sleep(1)
    raise AssertionError("No disposable signup confirmation message received")


def redeem_confirmation(opener, link):
    # The only link accepted by captured_confirmation is the numeric loopback
    # Auth endpoint. Do not follow the redirect or log a token-bearing URL.
    try:
        with opener.open(link, timeout=10) as response:
            status, location = response.status, response.headers.get("Location", "")
    except HTTPError as error:
        status, location = error.code, error.headers.get("Location", "")
    except (OSError, URLError):
        raise AssertionError("Disposable confirmation request failed") from None
    parsed = urlsplit(location)
    result = {**parse_qs(parsed.query), **parse_qs(parsed.fragment)}
    if (status not in {302, 303, 307, 308}
            or (parsed.scheme, parsed.hostname, parsed.port) not in {
                ("http", "127.0.0.1", 3000), ("http", "localhost", 3000)}
            or any(key in result for key in ("error", "error_code", "error_description"))):
        raise AssertionError("Email verification did not return the expected local success redirect")
    print("PASS: captured email confirmation link redeemed; local redirect verified")


def main():
    if len(sys.argv) != 3 or sys.argv[2] not in {"pass", "reject", "spent", "confirm"}:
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
    elif mode == "confirm":
        status, result = call("/signup", credentials, dummy)
        if not 200 <= status < 300 or result.get("access_token"):
            raise AssertionError("Unconfirmed signup must not return a session")
        print("PASS: CAPTCHA-verified signup requires email confirmation")
        first_message, _ = captured_confirmation(opener, email)
        status, result = call("/token?grant_type=password", credentials, dummy)
        if status != 400 or (result.get("error_code") or result.get("code")) != "email_not_confirmed":
            raise AssertionError("Unconfirmed email must not sign in")
        print("PASS: password sign-in blocked before email confirmation")
        resend = {"type": "signup", "email": email}
        deny("resend without CAPTCHA", "/resend", resend)
        # The local mailer deliberately retains the minimum send interval.
        time.sleep(2)
        accept("resend with verified dummy token", "/resend", resend, dummy)
        _, link = captured_confirmation(opener, email, excluded={first_message})
        redeem_confirmation(opener, link)
        deny("confirmed login without CAPTCHA", "/token?grant_type=password", credentials)
        accept("confirmed login with verified dummy token", "/token?grant_type=password",
               credentials, dummy, session=True)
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
