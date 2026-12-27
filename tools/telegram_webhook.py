"""Manual operator tool. Never run automatically during startup or deploy."""
import argparse
import os
import re

from telegram_nvidia import telegram_post


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["register", "remove"])
    parser.add_argument("--confirm", action="store_true", required=True)
    args = parser.parse_args()
    payload = {"drop_pending_updates": False}
    method = "deleteWebhook"
    if args.action == "register":
        url = os.getenv("TELEGRAM_WEBHOOK_URL", "")
        secret = os.getenv("TELEGRAM_WEBHOOK_SECRET", "")
        if not re.fullmatch(r"https://[a-z0-9.-]+/webhooks/telegram", url):
            parser.error("Set TELEGRAM_WEBHOOK_URL to the verified HTTPS endpoint.")
        if not re.fullmatch(r"[A-Za-z0-9_-]{32,256}", secret):
            parser.error("Invalid webhook secret configuration.")
        method = "setWebhook"
        payload.update(url=url, secret_token=secret, allowed_updates=["message"])
    try:
        telegram_post(method, payload, timeout=10)
    except Exception:
        parser.exit(1, "Webhook action unconfirmed. Check configuration before retrying.\n")
    print("Telegram accepted the webhook change.")


if __name__ == "__main__":
    main()
