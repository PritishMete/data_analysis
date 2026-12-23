"""AWS Lambda entry point for the complete InsightFlow ASGI application."""

from mangum import Mangum

import telegram_private
from core.db import engine
from main import app

_asgi = Mangum(app, lifespan="auto")


def handler(event, context):
    try:
        if event.get("rawPath") == telegram_private.PATH:
            return telegram_private.handle(event, engine)
        if event.get("rawPath") == "/v1/telegram/expenses":
            from telegram_panel import handle

            return handle(event, engine)
        return _asgi(event, context)
    except BaseException:
        # Failed invocations discard idle sockets. Successful requests retain
        # one connection, validated and age-limited by the engine on checkout.
        engine.pool.dispose()
        raise
