from email.message import EmailMessage
import os
import unittest

from firebase_authz.oracle_email import OracleEmailConfigurationError, send_email


class OracleEmailTests(unittest.TestCase):
    def test_send_email_uses_oracle_smtp_without_exposing_credentials(self):
        os.environ.update({
            "ORACLE_SMTP_HOST": "smtp.example.test",
            "ORACLE_SMTP_PORT": "587",
            "ORACLE_SMTP_USERNAME": "smtp-user",
            "ORACLE_SMTP_PASSWORD": "smtp-password",
            "ORACLE_SMTP_FROM": "sender@example.test",
        })

        class FakeSMTP:
            def __init__(self, host, port, timeout):
                assert (host, port, timeout) == ("smtp.example.test", 587, 20)
                self.logged_in = False
                self.sent = None

            def __enter__(self):
                return self

            def __exit__(self, *args):
                return False

            def starttls(self, context):
                assert context is not None

            def login(self, username, password):
                self.logged_in = (username, password)

            def send_message(self, message):
                self.sent = message
                assert b"List-Unsubscribe: <https://example.test/?token=" + b"a"*129 + b">" in message.as_bytes()
                assert message["List-Unsubscribe-Post"] == "List-Unsubscribe=One-Click"
                assert isinstance(message, EmailMessage)
                url = message["List-Unsubscribe"].strip("<>")
                assert message.get_body(("plain",)).get_content().rstrip().endswith(url)
                assert f'href="{url}">Unsubscribe' in message.get_body(("html",)).get_content()
                assert message["From"] == "sender@example.test"
                assert message["To"] == "recipient@example.test"

        fake = FakeSMTP
        import firebase_authz.oracle_email as oracle_email
        original = oracle_email.smtplib.SMTP
        oracle_email.smtplib.SMTP = fake
        try:
            send_email("recipient@example.test", "Subject", "Body", html_body="<body>Body</body>", unsubscribe_url="https://example.test/?token=" + "a"*129)
        finally:
            oracle_email.smtplib.SMTP = original

    def test_send_email_requires_complete_configuration(self):
        names = (
            "ORACLE_SMTP_HOST", "ORACLE_SMTP_PORT", "ORACLE_SMTP_USERNAME",
            "ORACLE_SMTP_PASSWORD", "ORACLE_SMTP_FROM",
        )
        previous = {name: os.environ.pop(name, None) for name in names}
        try:
            with self.assertRaises(OracleEmailConfigurationError):
                send_email("recipient@example.test", "Subject", "Body")
        finally:
            for name, value in previous.items():
                if value is not None:
                    os.environ[name] = value


if __name__ == "__main__":
    unittest.main()
