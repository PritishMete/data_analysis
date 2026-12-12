"""Optional notification mail via Oracle SMTP or Gmail API."""
from __future__ import annotations

import base64
import json
import os
from email import policy
from email.headerregistry import Address
from urllib.parse import urlencode
from urllib.request import HTTPRedirectHandler, Request, build_opener
import smtplib
import ssl
from email.message import EmailMessage
from html import escape


class OracleEmailConfigurationError(RuntimeError):
    """Oracle SMTP settings are missing or invalid."""


def _settings() -> tuple[str, int, str, str, str]:
    host = os.environ.get("ORACLE_SMTP_HOST", "").strip()
    username = os.environ.get("ORACLE_SMTP_USERNAME", "").strip()
    password = os.environ.get("ORACLE_SMTP_PASSWORD", "")
    sender = os.environ.get("ORACLE_SMTP_FROM", "").strip()
    try:
        port = int(os.environ.get("ORACLE_SMTP_PORT", "587"))
    except ValueError as exc:
        raise OracleEmailConfigurationError("ORACLE_SMTP_PORT must be an integer.") from exc
    if not host or not username or not password or not sender or not (1 <= port <= 65535):
        raise OracleEmailConfigurationError("Oracle SMTP configuration is incomplete.")
    return host, port, username, password, sender


class _NoRedirect(HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None


def _send_gmail(message: EmailMessage) -> None:
    opener = build_opener(_NoRedirect())
    grant = urlencode({
        "grant_type": "refresh_token",
        "refresh_token": os.environ["INSIGHTFLOW_GMAIL_REFRESH_TOKEN"],
        "client_id": os.environ["INSIGHTFLOW_GMAIL_CLIENT_ID"],
        "client_secret": os.environ["INSIGHTFLOW_GMAIL_CLIENT_SECRET"],
    }).encode()
    with opener.open(Request("https://oauth2.googleapis.com/token", data=grant), timeout=10) as response:
        access = json.load(response)["access_token"]
    raw = base64.urlsafe_b64encode(message.as_bytes(policy=policy.SMTP.clone(max_line_length=998))).decode()
    request = Request(
        "https://gmail.googleapis.com/gmail/v1/users/me/messages/send",
        data=json.dumps({"raw": raw}).encode(),
        headers={"Authorization": f"Bearer {access}", "Content-Type": "application/json"},
    )
    with opener.open(request, timeout=15) as response:
        if not json.load(response).get("id"):
            raise RuntimeError("Gmail did not confirm submission")


def send_email(to: str, subject: str, text_body: str, *, html_body: str | None = None, unsubscribe_url: str | None = None) -> None:
    """Send through exactly one provider to avoid duplicate delivery."""
    recipient = str(to or "").strip()
    if not recipient or "@" not in recipient:
        raise ValueError("A valid recipient email address is required.")
    provider = os.getenv("INSIGHTFLOW_MAIL_PROVIDER", "oracle").strip().lower()
    if provider == "gmail":
        sender = Address("InsightFlow", addr_spec=os.environ["INSIGHTFLOW_GMAIL_FROM"])
        recipient = Address(addr_spec=recipient)
    elif provider == "oracle":
        host, port, username, password, sender = _settings()
    else:
        raise ValueError("Unknown notification provider")
    message = EmailMessage()
    if unsubscribe_url:
        if not unsubscribe_url.startswith("https://") or any(c.isspace() or c in "<>" for c in unsubscribe_url):
            raise ValueError("Invalid unsubscribe URL")
        # Keep the signed URL on one ASCII header line during SMTP serialization.
        message.policy = message.policy.clone(max_line_length=998)
        message["List-Unsubscribe"] = f"<{unsubscribe_url}>"
        message["List-Unsubscribe-Post"] = "List-Unsubscribe=One-Click"
        text_body = f"{text_body.rstrip()}\n\nUnsubscribe from optional InsightFlow emails:\n{unsubscribe_url}"
        if html_body:
            footer = f'<p><a href="{escape(unsubscribe_url)}">Unsubscribe from optional InsightFlow emails</a></p>'
            end = html_body.lower().rfind("</body>")
            html_body = html_body + footer if end == -1 else html_body[:end] + footer + html_body[end:]
    message["From"] = sender
    message["To"] = recipient
    message["Subject"] = str(subject or "").strip()
    message.set_content(str(text_body or ""))
    if html_body:
        message.add_alternative(html_body, subtype="html")
    if provider == "gmail":
        return _send_gmail(message)
    with smtplib.SMTP(host, port, timeout=20) as smtp:
        smtp.starttls(context=ssl.create_default_context())
        smtp.login(username, password)
        smtp.send_message(message)
