import pytest

import telegram_analysis as analysis
import telegram_questions as ledger


@pytest.mark.parametrize("query", [
    "How many rows and columns are there, and how many missing values are in each column?",
    "hw mny rws adn colums and mising valus per col?",
    "shw missng vaues",
    "hwo mnay rows and cloumns?",
])
def test_profile_without_router(query, monkeypatch):
    frame = analysis.read_file(b"Item,Price\nA,5\nA,5\nB,\nC,7\n", ".csv")
    before = frame.copy()
    monkeypatch.setattr(analysis, "strict_enabled", lambda: pytest.fail("called planner"))
    result = analysis.analyze(query, frame)
    assert "4 rows" in result and "2 columns" in result
    assert "Item: 0" in result and "Price: 1" in result
    assert frame.equals(before)


def test_scope():
    for text in ("fill mising values", "sales by region", "missing values for Bob"):
        assert not analysis._profile_question(text)
    assert ledger.question("shw debtis under 500")
    assert ledger._read_question("shw debtis under 500") == "show debits under 500"
    assert ledger.question("totl expnses?")
    assert not ledger.question("/save")
