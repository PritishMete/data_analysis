"""AWS Lambda entry point for the complete InsightFlow ASGI application."""

from mangum import Mangum

from main import app


handler = Mangum(app, lifespan="auto")
