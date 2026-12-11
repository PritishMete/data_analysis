import importlib.util
from pathlib import Path


def test_lambda_entrypoint_declares_asgi_handler():
    source = Path(__file__).parents[1] / "lambda_handler.py"
    text = source.read_text(encoding="utf-8")
    assert "Mangum(app, lifespan=\"auto\")" in text
    assert "from main import app" in text
