import base64
import os
from uuid import uuid4

import pytest
from cryptography.exceptions import InvalidTag

from core.excel_handoff_crypto import handoff_cipher, seal_refresh_token, unseal_refresh_token


def test_ciphertext_bound_to_transaction(monkeypatch):
    monkeypatch.setenv("INSIGHTFLOW_EXCEL_HANDOFF_ENCRYPTION_KEY", base64.urlsafe_b64encode(os.urandom(32)).decode())
    transaction = uuid4()
    sealed = seal_refresh_token(transaction, "test-only")
    assert unseal_refresh_token(transaction, sealed) == "test-only"
    with pytest.raises(InvalidTag):
        unseal_refresh_token(uuid4(), sealed)
    with pytest.raises(InvalidTag):
        unseal_refresh_token(transaction, sealed[:-1] + bytes([sealed[-1] ^ 1]))


def test_render_generated_standard_base64_key_is_accepted(monkeypatch):
    # Render generateValue produces standard Base64. This deterministic key
    # includes both '+' and '/', which distinguish it from URL-safe Base64.
    key = bytes([0xfb, 0xef, 0xff]) * 10 + bytes([0xfb, 0xef])
    encoded = base64.b64encode(key).decode("ascii")
    assert "+" in encoded and "/" in encoded
    monkeypatch.setenv("INSIGHTFLOW_EXCEL_HANDOFF_ENCRYPTION_KEY", encoded)
    handoff_cipher()


def test_urlsafe_base64_key_is_accepted(monkeypatch):
    key = bytes([0xfb, 0xef, 0xff]) * 10 + bytes([0xfb, 0xef])
    encoded = base64.urlsafe_b64encode(key).decode("ascii")
    assert "-" in encoded and "_" in encoded
    monkeypatch.setenv("INSIGHTFLOW_EXCEL_HANDOFF_ENCRYPTION_KEY", encoded)
    handoff_cipher()


@pytest.mark.parametrize("value", ["", "invalid", "YQ=="])
def test_key_fails_closed(monkeypatch, value):
    monkeypatch.setenv("INSIGHTFLOW_EXCEL_HANDOFF_ENCRYPTION_KEY", value)
    with pytest.raises(RuntimeError):
        handoff_cipher()
