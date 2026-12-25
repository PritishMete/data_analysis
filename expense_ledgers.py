"""Shared owner-scoped ledger naming and amount conventions (integer paise)."""

import re

from sqlalchemy import text

# A previous version may write a record without a ledger during rollout.
LEDGER_SQL = """COALESCE(ledger, CASE WHEN category IN
    ('Slice / Opening','Slice / Transfer','Slice / Income','Slice / Spending')
    THEN 'Slice' ELSE 'Personal' END)"""


def ledger_name(value):
    if not isinstance(value, str):
        raise ValueError("Invalid ledger name")
    name = " ".join(value.split()).title()
    if not re.fullmatch(r"[A-Za-z][A-Za-z0-9 -]{0,23}", name) or name in {
        "All", "All Ledgers", "All Accounts", "Ledgers", "Overview"
    }:
        raise ValueError("Invalid ledger name")
    return name


def balances(db, owner):
    records = db.execute(
        text(f"""
        SELECT {LEDGER_SQL} AS book, SUM(CASE WHEN kind='income' THEN paise ELSE -paise END) AS total
        FROM personal_finance.entries WHERE owner_id=:owner GROUP BY {LEDGER_SQL} ORDER BY book
        """),
        {"owner": owner},
    )
    return {r.book: int(r.total) for r in records}


def saved_category(book, category):
    """Store the parser's four labels under the selected book."""
    return book + category.removeprefix("Slice")


def statement_category(book, category, amount):
    # Freeform web categories are regular credits/debits. Preserve the original
    # category in the website and map only cash-flow semantics for export.
    if category in {book + " / Opening", book + " / Transfer"}:
        return "Slice" + category[len(book):]
    return "Slice / Income" if amount > 0 else "Slice / Spending"
