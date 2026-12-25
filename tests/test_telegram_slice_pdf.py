import pytest

import telegram_private as bot
from telegram_slice_pdf import _HEADER, _statement, preview_pdf

LINES = [
    _HEADER, "+ + - =", "₹100 ₹20 ₹1.50 ₹3 ₹118.50",
    "01 May '25 Add money ref1 ₹20 ₹120",
    "02 May '25 Daily interest cr. ref2 ₹1.50 ₹121.50",
    "02 May '25 Transfer to savings ref3 -₹3 ₹118.50",
]


def test_slice_preview():
    reply = _statement(LINES)
    assert "Debit" in reply and "Credit" in reply
    assert "121.50" in reply and "Closing 118.50" in reply
    assert "ref1" not in reply and "Nothing saved" in reply


@pytest.mark.parametrize("i", [2, 3, 4, 5])
def test_reject_mismatch(i):
    broken = LINES.copy()
    broken[i] += "1"
    with pytest.raises(ValueError):
        _statement(broken)


def test_pdf_does_not_call_planner(monkeypatch):
    monkeypatch.setenv("TELEGRAM_ALLOW_FILES", "1")
    monkeypatch.setattr(bot, "_download", lambda doc: b"bad")
    doc = dict(file_name="statement.pdf", file_size=3, file_id="file")
    assert "Nothing saved" in bot._answer({"document": doc}, 123)
    assert "Nothing saved" in preview_pdf(b"%PDF-invalid")
