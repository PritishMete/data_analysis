"""One short, private Step Functions wait per changed chat deadline."""

import http.client
import json
import logging
import os
import re

_EVENT = "insightflow.telegram.expire"
_LOG = logging.getLogger(__name__)


def start(context, deadline):
    import boto3
    from botocore.config import Config

    # No account configuration, key, message or user identifier in the payload.
    arn = context.invoked_function_arn.split(":")
    if arn[:3] != ["arn", "aws", "lambda"] or arn[5:7] != [
        "function",
        "insightflow-backend",
    ]:
        raise ValueError("Invalid timer context")
    region, account = arn[3:5]
    client = boto3.client(
        "stepfunctions",
        region_name=region,
        config=Config(
            connect_timeout=2, read_timeout=3, retries={"total_max_attempts": 2}
        ),
    )
    client.start_execution(
        stateMachineArn=f"arn:aws:states:{region}:{account}:stateMachine:insightflow-telegram-expiry",
        name=f"chat-{deadline}",
        input=json.dumps({"deadline": deadline}),
    )


def is_expiry(event):
    # Function URL requests always have an HTTP envelope. Do not accept a
    # scheduled event inside the public request body or query string.
    return (
        isinstance(event, dict)
        and event.keys() == {"source", "deadline"}
        and event["source"] == _EVENT
        and type(event["deadline"]) is int
        and event["deadline"] > 0
    )


def _notify():
    token = os.environ["TELEGRAM_BOT_TOKEN"]
    if not re.fullmatch(r"[0-9]{5,16}:[A-Za-z0-9_-]{30,128}", token):
        raise ValueError("Invalid bot configuration")
    payload = {
        "chat_id": int(os.environ["TELEGRAM_OWNER_ID"]),
        "text": "Expenses locked after 5 minutes of inactivity. Send /expenses to unlock.",
        "protect_content": True,
        "disable_notification": True,
        "link_preview_options": {"is_disabled": True},
    }
    conn = http.client.HTTPSConnection("api.telegram.org", timeout=5)
    try:
        conn.request(
            "POST",
            f"/bot{token}/sendMessage",
            body=json.dumps(payload).encode(),
            headers={"Content-Type": "application/json"},
        )
        response = conn.getresponse()
        if (
            response.status != 200
            or json.loads(response.read(16384)).get("ok") is not True
        ):
            raise RuntimeError("Notice rejected")
    finally:
        conn.close()


def expire(engine, deadline):
    from telegram_expenses import expire_chat

    try:
        claimed = expire_chat(engine, deadline)
    except Exception:
        # Step Functions can retry the check without storing any DB details.
        raise RuntimeError("Expense expiry check unavailable") from None
    if not claimed:
        return {"status": "superseded"}
    try:
        _notify()
    except Exception:
        # Locking must not depend on Telegram availability. Do not replay a
        # possibly accepted message or leak an exception containing the bot URL.
        _LOG.warning("telegram_expiry notice=unconfirmed")
        return {"status": "locked_delivery_unconfirmed"}
    return {"status": "locked_notified"}
