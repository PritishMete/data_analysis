"""Transport configuration tests. No network, real credentials or external providers."""
import pytest
from fastapi import HTTPException

from memory_engine import chat_runtime as rpc
from telegram_nvidia import contains_credential


@pytest.mark.parametrize("key", ["INSIGHTFLOW_CHAT_DATABASE_URL", "INSIGHTFLOW_CHAT_SIGNING_KEY"])
def test_partial_config_denied_and_filtered(monkeypatch, key):
    for name in ("INSIGHTFLOW_CHAT_DATABASE_URL", "INSIGHTFLOW_CHAT_SIGNING_KEY"):
        monkeypatch.delenv(name, raising=False)
    monkeypatch.setenv(key, "synthetic-value")
    with pytest.raises(HTTPException) as error:
        rpc.database(object())
    assert error.value.status_code == 503
    assert contains_credential("check synthetic-value")


def test_signed_call_is_bound_to_transaction_and_scope(monkeypatch):
    class Capture:
        tx = "101"

        def scalar(self, stmt, params=None):
            if params is None:
                return self.tx
            self.signature = params["sig"]
            return True

    monkeypatch.setenv("INSIGHTFLOW_CHAT_SIGNING_KEY", "ab" * 32)
    conn = Capture()
    rpc.request(conn, "authorize", subject="one", p="p", w="w")
    first = conn.signature
    rpc.request(conn, "authorize", subject="two", p="p", w="w")
    assert first != conn.signature
    conn.tx = "102"
    rpc.request(conn, "authorize", subject="one", p="p", w="w")
    assert first != conn.signature
