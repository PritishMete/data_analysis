"""Private ledger questions. Never submit messages or records to a model."""

import calendar
import re
from datetime import date
from decimal import Decimal
from types import SimpleNamespace

from sqlalchemy import text

import telegram_context as memory
from expense_ledgers import LEDGER_SQL, balances
from slice_notes import money

_HINT = (
    "Try: Show debits up to Rs 500 from 1-23 December 2026. "
    "Say 'not added back' to check repayments."
)
_NUM = r"(?:rs\.?|inr|₹)?\s*(\d+(?:\.\d{1,2})?)"
_MONTHS = {
    s.lower(): n
    for n in range(1, 13)
    for s in (calendar.month_name[n], calendar.month_abbr[n])
}


_QUERY_TYPOS = {
    "shw": "show", "hw": "how", "mny": "many",
    "debitss": "debits", "debtis": "debits", "deibts": "debits",
    "credtis": "credits", "credts": "credits", "expnses": "expenses",
    "expences": "expenses", "transactons": "transactions", "totl": "total",
}


def _read_question(raw):
    return re.sub(r"\b[a-z]+\b", lambda m: _QUERY_TYPOS.get(m[0], m[0]), raw.lower())


def question(raw):
    q = _read_question(raw)
    return (
        not q.startswith("/")
        and bool(
            re.search(
                r"\b(debits?|debited|deducted|credits?|credited|expenses?|spent|spending|transactions?)\b",
                q,
            )
        )
        and bool(
            re.search(
                r"^(?:please |ok(?:ay)?[,.]? )?(?:check|what|how|show|give|which|list|find|tell|calculate|total|can you|are there)\b|\?|\b(?:up to|under|pending|unreimbursed|not added)\b",
                q,
            )
        )
    )


def period(q):
    months = list(re.finditer(r"\b(" + "|".join(_MONTHS) + r")\b", q))
    if not months:
        if re.search(r"\b(?:today|yesterday|week|month|year|20\d\d)\b|\d/\d", q):
            raise ValueError
        return None, None
    m = months[0]
    month = _MONTHS[m[1]]
    years = set(re.findall(r"\b20\d\d\b", q))
    if len(years) != 1 or any(_MONTHS[x[1]] != month for x in months):
        raise ValueError
    year = int(years.pop())
    days = re.search(
        r"\b(?:(\d{1,2})\s*(?:-|to)\s*)?(\d{1,2})(?:st|nd|rd|th)?\s*$", q[: m.start()]
    )
    first, last = (
        (int(days[1] or days[2]), int(days[2]))
        if days
        else (1, calendar.monthrange(year, month)[1])
    )
    if last < first:
        raise ValueError
    return date(year, month, first), date(year, month, last)


def bounds(q):
    q = re.sub(
        r"\b\d{1,2}\s*(?:-|to)\s*\d{1,2}\s+(?:" + "|".join(_MONTHS) + r")\b", "", q
    )
    q = re.sub(r"between (.+?) and ", r"\1-", q, count=1)
    span = re.search(
        r"(?:from\s+)?" + _NUM + r"\s*(?:-|to)\s*" + _NUM + r"(?!\d)",
        q,
    )
    upper = re.search(
        r"\b(up to|upto|under|below|less than|at most|within)\s*" + _NUM, q
    )
    if upper:
        return 0, int(Decimal(upper[2]) * 100) - int(
            upper[1] in ("under", "below", "less than")
        )
    if span:
        return tuple(int(Decimal(x) * 100) for x in span.groups())
    return 0, None


def reconcile(rows):
    """Only pair a later Add money with consecutive same-day withdrawals."""
    excluded = set()
    notes = []
    for i, credit in enumerate(rows):
        if credit.kind != "income" or credit.description.casefold() != "add money":
            continue
        left = credit.paise
        group = []
        for j in range(i - 1, -1, -1):
            item = rows[j]
            if (credit.occurred - item.occurred).days > 1:
                break
            if item.kind == "income" and item.description == "Interest":
                continue
            if (
                j in excluded
                or item.kind == "income"
                or item.paise > left
                or (group and item.occurred != rows[group[0]].occurred)
            ):
                break
            group.append(j)
            left -= item.paise
            if left == 0:
                excluded.update(group)
                notes.append(
                    f"{credit.occurred:%d %b}: "
                    + " + ".join(money(rows[k].paise) for k in group)
                    + " matched "
                    + money(credit.paise)
                )
                break
    return excluded, notes


def answer(db, row, raw):
    q = re.sub(r"(?<=\d),(?=\d)", "", _read_question(raw).replace("–", "-").replace("—", "-"))
    history = memory.read(row)
    if q in {"forget context", "clear context", "/forget"}:
        memory.write(db, row, [])
        return "Question memory cleared. Saved entries unchanged."
    back = q in {"undo filter", "go back"}
    if back:
        if len(history) < 2:
            return "No previous filter in this session."
        history.pop()
    continuing = back or "FOLLOW_UP" in memory.signals(q)
    prev = history[-1] if continuing and history else {}
    if not prev and continuing and not set(memory.signals(q)) & {"INFLOW", "OUTFLOW"}:
        return "Ask a ledger question first, for example: Show my debits under 500."
    books = list(balances(db, row.owner_id))
    named = [
        b for b in books if re.search(r"(?<!\w)" + re.escape(b.lower()) + r"(?!\w)", raw.lower())
    ]
    book = (
        named[0]
        if len(named) == 1
        else prev.get("book")
        or row.active_ledger
        or (books[0] if len(books) == 1 else None)
    )
    if not book or len(named) > 1 or ("slice" in q and book.lower() != "slice"):
        return "Choose one saved ledger with /ledgers first."
    if book not in books or (prev and prev["book"] != book):
        return "Start a new question for that ledger."
    # A conversational example after a complete filter is not a second date filter.
    scope_text = re.split(r"\b(?:like|for example|exclude|excluding)\b", q, maxsplit=1)[
        0
    ]
    if any(word in _MONTHS for word in scope_text.split()) and not re.search(
        r"\b20\d\d\b", scope_text
    ):
        first, last = db.execute(
            text(f"""
            SELECT MIN(occurred), MAX(occurred) FROM personal_finance.entries
            WHERE owner_id=:owner AND {LEDGER_SQL}=:book
        """),
            {"owner": row.owner_id, "book": book},
        ).one()
        if first and str(first)[:4] == str(last)[:4]:
            scope_text += " " + str(first)[:4]
    try:
        start, end = period(scope_text)
        low, high = bounds(scope_text)
    except ValueError:
        return (
            "Please specify one month with its year or a range like 1-23 December 2026."
        )
    if (high is not None and low > high) or re.search(
        r"\b(over|above|greater than|more than|at least)\b", q
    ):
        return _HINT
    pending = bool(
        re.search(
            r"not added|not been added|not repaid|not returned|unpaid|pending|unreimbursed|added back|covered by|returned|exclude|repaid|don't count",
            q,
        )
    )
    credit = bool(re.search(r"\bcredits?\b|credited", scope_text)) and not re.search(
        r"debit|deduct|spent|expense", q
    )
    cues = memory.signals(q)
    credit = "INFLOW" in cues and "OUTFLOW" not in cues or credit
    excluded = list(prev.get("excluded", []))
    description_filter = None
    if prev:
        if not start and prev["start"]:
            start, end = (
                date.fromisoformat(prev["start"]),
                date.fromisoformat(prev["end"]),
            )
        if high is None:
            low, high = prev["low"], prev["high"]
        if not {"INFLOW", "OUTFLOW"}.intersection(cues):
            credit = prev["credit"]
        pending = (prev["pending"] or "UNMATCHED" in cues) and not credit
        if "REMOVE" in cues:
            value = re.search(
                r"(?:without|remove|exclude|excluding|leave out|skip|ignore)\s+(?:the\s+)?"
                + _NUM,
                q,
            )
            if len(excluded) >= 12:
                return "Start a fresh question to change more filters."
            if value:
                excluded.append(int(Decimal(value[1]) * 100))
            else:
                description_filter = re.split(
                    r"\b(?:without|remove|exclude|excluding|leave out|skip|ignore)\s+(?:the\s+)?",
                    q,
                )[-1].strip(" .?!")
                if not description_filter or len(description_filter) > 60:
                    return "Which amount should I exclude?"
    if credit and pending:
        return _HINT
    dates = "AND occurred BETWEEN :start AND :end" if start else ""
    params = {"owner": row.owner_id, "book": book}
    if start:
        params.update(start=start, end=end)
    items = db.execute(
        text(f"""
        SELECT occurred, kind, description, paise FROM personal_finance.entries
        WHERE owner_id=:owner AND {LEDGER_SQL}=:book AND category<>:opening
        {dates} ORDER BY occurred, entry_id LIMIT 5001
    """),
        dict(params, opening=book + " / Opening"),
    ).all()
    if len(items) > 5000:
        return "Too many entries. Choose a shorter date range."
    items = [
        SimpleNamespace(
            occurred=date.fromisoformat(str(r.occurred)),
            kind=r.kind,
            description=r.description,
            paise=int(r.paise),
        )
        for r in items
    ]
    skip, notes = reconcile(items) if pending else (set(), [])
    selected = [
        r
        for i, r in enumerate(items)
        if i not in skip
        and (r.kind == "income") == credit
        and low <= r.paise
        and (high is None or r.paise <= high)
    ]
    for amount in excluded:
        matches = [r for r in selected if r.paise == amount]
        if not matches:
            return "That amount isn't in the current selection. Filters unchanged."
        selected.remove(matches[0])
    if description_filter:
        matches = [r for r in selected if description_filter in r.description.lower()]
        if len(matches) != 1 or sum(r.paise == matches[0].paise for r in selected) != 1:
            return "I couldn't identify one unique amount. Try: What if I exclude 75?"
        selected.remove(matches[0])
        excluded.append(matches[0].paise)
    op = prev["op"] if back else memory.operation(raw)
    filters = {
        "book": book,
        "start": str(start) if start else None,
        "end": str(end) if end else None,
        "low": low,
        "high": high,
        "credit": credit,
        "pending": pending,
        "excluded": excluded,
        "op": op,
    }
    if not back:
        if not continuing:
            history = []
        history.append(filters)
    memory.write(db, row, history)
    scope = f"{start:%d %b} to {end:%d %b %Y}" if start else "all saved dates"
    label = "credits" if credit else "debits"
    lines = [
        f"{book} · {scope}",
        f"{len(selected)} {label} · Total {money(sum(r.paise for r in selected))}",
    ]
    if excluded:
        lines.append(
            "Excluded one per amount: " + ", ".join(money(x) for x in excluded)
        )
    if op in ("MAX", "MIN", "MEAN") and selected:
        amounts = [x.paise for x in selected]
        value = {
            "MAX": max(amounts),
            "MIN": min(amounts),
            "MEAN": (sum(amounts) + len(amounts) // 2) // len(amounts),
        }[op]
        lines.append(op.title() + " " + money(value))
    if high is not None:
        lines.append(f"Range {money(low)} to {money(high)}")
    if pending:
        lines.append("Estimated matches by amount and timing within this period:")
        lines.extend(notes[:5] or ["No matching Add money credits."])
    lines.extend(f"{r.occurred:%d %b %Y}  {money(r.paise)}" for r in selected[:50])
    if len(selected) > 50:
        lines.append("First 50 shown. Total includes all matches.")
    return "\n".join(lines)[:3800]
