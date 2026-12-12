"""Small, server-only Oracle Email Delivery SMTP client."""
from __future__ import annotations

import os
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


def send_email(to: str, subject: str, text_body: str, *, html_body: str | None = None, unsubscribe_url: str | None = None) -> None:
    """Send one application email through Oracle SMTP using STARTTLS."""
    recipient = str(to or "").strip()
    if not recipient or "@" not in recipient:
        raise ValueError("A valid recipient email address is required.")
    host, port, username, password, sender = _settings()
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
    with smtplib.SMTP(host, port, timeout=20) as smtp:
        smtp.starttls(context=ssl.create_default_context())
        smtp.login(username, password)
        smtp.send_message(message)
