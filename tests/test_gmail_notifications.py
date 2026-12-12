import base64
import json
from email import message_from_bytes
from io import BytesIO
from unittest.mock import Mock

import pytest

from firebase_authz import oracle_email as mail


@pytest.mark.parametrize("success", [True, False])
def test_gmail_delivery(monkeypatch, success):
    monkeypatch.setenv("INSIGHTFLOW_MAIL_PROVIDER", "gmail")
    monkeypatch.setenv("INSIGHTFLOW_GMAIL_FROM", "sender@example.org")
    for key in ("REFRESH_TOKEN", "CLIENT_ID", "CLIENT_SECRET"):
        monkeypatch.setenv("INSIGHTFLOW_GMAIL_" + key, "fixture")
    opener = Mock()
    opener.open.side_effect = [
        BytesIO(b'{"access_token":"test"}'),
        BytesIO(b'{"id":"accepted"}') if success else TimeoutError(),
    ]
    monkeypatch.setattr(mail, "build_opener", lambda *args: opener)
    monkeypatch.setattr(mail.smtplib, "SMTP", lambda *args: pytest.fail("Unexpected fallback"))
    url = "https://example.org/optout?token=test"
    def send():
        mail.send_email("user@example.org", "Test", "Hi", unsubscribe_url=url)
    if success:
        send()
    else:
        with pytest.raises(TimeoutError):
            send()
    assert opener.open.call_count == 2
    request = opener.open.call_args.args[0]
    assert request.full_url == "https://gmail.googleapis.com/gmail/v1/users/me/messages/send"
    message = message_from_bytes(base64.urlsafe_b64decode(json.loads(request.data)["raw"]))
    assert message["List-Unsubscribe"] == f"<{url}>"
    assert message["List-Unsubscribe-Post"] == "List-Unsubscribe=One-Click"
    assert url.encode() in message.get_payload(decode=True)
    assert message["To"] == "user@example.org"
    assert "sender@example.org" in message["From"]
