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


# Reserve bot actions, including aliases for exports. Names stay valid even
# when the shortest spelling would shadow an action such as /lock.
RESERVED = frozenset("""
    start help profile settings expenses expense income verify unlock lock cancel
    save balance balances ledger ledgers use sheet seat link pdf image photo picture
    png table statement note topics new
""".split())


def _shortcut(name, taken):
    stem = re.sub(r" expenses?$", "", name.lower())
    stem = re.sub(r"[ -]+", "_", stem).strip("_")
    if stem in RESERVED:
        stem += "_ledger"
    slug = stem
    index = 1
    while slug in taken:
        index += 1
        suffix = f"_{index}"
        slug = stem[:32 - len(suffix)] + suffix
    return slug


def topics(db, owner, existing=None):
    """Include pre-migration books without writing during read-only operations."""
    mapping = dict(db.execute(text("""
        SELECT name, shortcut FROM personal_finance.topics
        WHERE owner_id=:owner ORDER BY name
    """), {"owner": owner}).tuples().all())
    if existing is None:
        existing = db.scalars(text(f"""
            SELECT DISTINCT {LEDGER_SQL} FROM personal_finance.entries WHERE owner_id=:owner
        """), {"owner": owner}).all()
    taken = set(mapping.values())
    for name in sorted(set(existing) - mapping.keys()):
        mapping[name] = _shortcut(name, taken)
        taken.add(mapping[name])
    return mapping


def ensure_topic(db, owner, label):
    """Pin the first free alias. Concurrent writers share neither names nor aliases across owners."""
    name = ledger_name(label)
    for _ in range(4):
        mapping = topics(db, owner)
        shortcut = mapping.get(name) or _shortcut(name, set(mapping.values()))
        reserved = db.execute(text("""
            INSERT INTO personal_finance.topics(owner_id, name, shortcut)
            VALUES (:owner, :name, :shortcut)
            ON CONFLICT DO NOTHING RETURNING shortcut
        """), {"owner": owner, "name": name, "shortcut": shortcut}).scalar_one_or_none()
        if reserved:
            return name, reserved
        found = db.scalar(text("""
            SELECT shortcut FROM personal_finance.topics WHERE owner_id=:owner AND name=:name
        """), {"owner": owner, "name": name})
        if found:
            return name, found
    raise RuntimeError("Retry topic creation")


def saved_category(book, category):
    """Store the parser's four labels under the selected book."""
    return book + category.removeprefix("Slice")


def statement_category(book, category, amount):
    # Freeform web categories are regular credits/debits. Preserve the original
    # category in the website and map only cash-flow semantics for export.
    if category in {book + " / Opening", book + " / Transfer"}:
        return "Slice" + category[len(book):]
    return "Slice / Income" if amount > 0 else "Slice / Spending"
