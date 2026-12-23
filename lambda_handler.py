"""AWS Lambda entry point for the complete InsightFlow ASGI application."""

from mangum import Mangum

import telegram_private
import telegram_timer
from core.db import engine
from main import app

_asgi = Mangum(app, lifespan="auto")


def handler(event, context):
    try:
        if telegram_timer.is_expiry(event):
            return telegram_timer.expire(engine, event["deadline"])
        if event.get("rawPath") == telegram_private.PATH:
            return telegram_private.handle(
                event, engine, schedule=lambda deadline: telegram_timer.start(context, deadline)
            )
        if event.get("rawPath") == "/v1/telegram/sheet":
            from telegram_sheet import handle

            return handle(event, engine)
        if event.get("rawPath") == "/v1/telegram/expenses":
            from telegram_panel import handle

            return handle(event, engine)
        return _asgi(event, context)
    except BaseException:
        # Failed invocations discard idle sockets. Successful requests retain
        # one connection, validated and age-limited by the engine on checkout.
        engine.pool.dispose()
        raise
