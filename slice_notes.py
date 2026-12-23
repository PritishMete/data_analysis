"""Deterministic INR note parsing. No model, network, floating point or eval."""

import calendar
import re
from datetime import date

from sqlalchemy import text

OPENING = "Slice / Opening"
TRANSFER = "Slice / Transfer"
INCOME = "Slice / Income"
SPENDING = "Slice / Spending"
_MONEY = r"(?:₹\s*|INR\s+|Rs\.?\s*)?(?:\d{1,3}(?:,\d{2})*,\d{3}|\d{1,3}(?:,\d{3})+|\d{1,9})(?:\.\d{1,2})?"
_EXPR = rf"{_MONEY}(?:\s*\+\s*{_MONEY})*"
_LABEL = r"[^\d+₹\-\s][^\d+₹\-]{0,69}?"
_AFTER = re.compile(rf"({_LABEL})\s+([+-]?)\s*({_EXPR})", re.I | re.ASCII)
_BEFORE = re.compile(rf"([+-]?)\s*({_EXPR})\s+({_LABEL})", re.I | re.ASCII)
_RANGE = re.compile(r"([a-z]+) (\d{1,2})(?:\s*-\s*(?:([a-z]+) )?(\d{1,2}))?", re.I)
_MONTHS = {
    label.casefold(): i
    for i in range(1, 13)
    for label in (calendar.month_name[i], calendar.month_abbr[i])
}


class NoteError(ValueError):
    """Public, fixed messages only."""


def money(paise):
    whole, fraction = divmod(abs(paise), 100)
    return f"{'-' if paise < 0 else ''}₹{whole:,}.{fraction:02}"


def _paise(raw):
    cleaned = re.sub(r"^(?:₹|INR|Rs\.?)\s*", "", raw.strip(), flags=re.I).replace(
        ",", ""
    )
    whole, _, fraction = cleaned.partition(".")
    value = int(whole) * 100 + int(fraction.ljust(2, "0"))
    if value > 99_999_999_999:
        raise NoteError("Amount too large for My expenses.")
    return value


def _period(line, today, previous):
    if re.fullmatch(r"20\d\d-\d\d-\d\d", line):
        return date.fromisoformat(line), ""
    match = _RANGE.fullmatch(line)
    if not match or match[1].casefold() not in _MONTHS:
        return None
    month = _MONTHS[match[1].casefold()]
    day = int(match[2])
    if previous:
        year = previous.year + int(month < previous.month)
    else:
        year = today.year - int((month, day) > (today.month, today.day))
    first = date(year, month, day)
    if not match[4]:
        return first, ""
    last_month = _MONTHS[match[3].casefold()] if match[3] else month
    last = date(year + int(last_month < month), last_month, int(match[4]))
    if last < first:
        raise ValueError
    return first, f" ({first:%d %b}–{last:%d %b})"


def parse_note(note, today):
    if len(note) > 1600:
        raise NoteError("Send a shorter note, up to 1,600 characters.")
    lines = [
        " ".join(x.split()).replace("−", "-").replace("–", "-")
        for x in note.splitlines()
        if x.strip()
    ]
    when, period, total = None, "", None
    entries = []
    saw_opening = False
    i = 0
    while i < len(lines):
        line = lines[i]
        i += 1
        if line.casefold() in ("slice", "slice account", "/slice"):
            continue
        try:
            dates = _period(line, today, when)
        except (ValueError, KeyError):
            raise NoteError(
                "Check the statement dates. Use YYYY-MM-DD for a specific date."
            ) from None
        if dates:
            when, period = dates
            if i == len(lines):
                raise NoteError("Add an entry after the date.")
            continue
        if re.fullmatch(
            r"(?:(?:closing )?opening balance|total|closing balance):?", line, re.I
        ) and i < len(lines):
            line += " " + lines[i]
            i += 1
        if m := _AFTER.fullmatch(line):
            label, sign, expr = m.groups()
        elif m := _BEFORE.fullmatch(line):
            sign, expr, label = m.groups()
        else:
            raise NoteError(
                f"Check line {i}. Use +500 salary or -80 lunch. Nothing saved."
            )
        label = label.strip().rstrip(":").strip()
        if not label or not label.isprintable() or not any(c.isalpha() for c in label):
            raise NoteError("Give each amount a short description.")
        key = label.casefold()
        amounts = [_paise(raw) for raw in expr.split("+")]
        if key in ("total", "closing balance"):
            if total is not None or len(amounts) != 1 or i != len(lines):
                raise NoteError("Use one closing total at the end.")
            total = amounts[0] * (-1 if sign == "-" else 1)
            continue
        if key in ("opening balance", "closing opening balance"):
            if entries or saw_opening or len(amounts) != 1 or sign == "-":
                raise NoteError("Use one non-negative opening balance at the start.")
            saw_opening = True
            category, label, sign = OPENING, "Opening balance", "+"
            if amounts == [0]:
                continue
        elif key in (
            "from personal fund",
            "from personal funds",
            "transfer in",
            "transfer out",
            "personal fund",
        ):
            sign = sign or ("-" if key == "transfer out" else "+")
            category = TRANSFER
        else:
            if not sign:
                credit = key.startswith(
                    ("from ", "received ", "interest", "salary", "refund")
                ) or key.endswith(" payment")
                sign = "+" if credit else "-"
            category = INCOME if sign == "+" else SPENDING
        if len(entries) + len(amounts) > 15 or min(amounts) <= 0:
            raise NoteError("Use up to 15 non-zero entries per note.")
        for amount in amounts:
            entries.append(
                {
                    "occurred": (when or today).isoformat(),
                    "category": category,
                    "description": label + period,
                    "paise": amount if sign == "+" else -amount,
                }
            )
    if not entries:
        raise NoteError(
            "Send a note with amounts, for example -80 lunch and +500 refund on separate lines."
        )
    return entries, total


def slice_state(db, owner):
    row = db.execute(
        text("""
        SELECT SUM(CASE WHEN kind='income' THEN paise ELSE -paise END) AS balance,
               SUM(CASE WHEN category=:opening THEN 1 ELSE 0 END) AS openings
          FROM personal_finance.entries WHERE owner_id=:owner
           AND category IN (:opening,:transfer,:income,:spending)
    """),
        dict(
            owner=owner,
            opening=OPENING,
            transfer=TRANSFER,
            income=INCOME,
            spending=SPENDING,
        ),
    ).one()
    return (None if row.balance is None else int(row.balance)), bool(row.openings)


def preview(entries, total, balance, confirmation=None):
    closing = (balance or 0) + sum(row["paise"] for row in entries)
    out = ["Slice · review before saving"]
    if balance is not None:
        out.append(f"Recorded balance {money(balance)}")
    for row in entries:
        amount = row["paise"]
        out.append(
            f"{row['occurred']}  {'+' if amount > 0 else ''}{money(amount)}  {row['description']}"
        )
    out.append(f"\nCalculated balance {money(closing)}")
    if total is not None and total != closing:
        diff = closing - total
        out.append(
            f"⚠ {money(abs(diff))} {'above' if diff > 0 else 'below'} your stated {money(total)}. No rounding."
        )
    elif total is not None:
        out.append("Matches your total.")
    out.append("Check the signs and dates. Ranges use the first day.")
    if confirmation:
        out.append(f"Save these entries with /save {confirmation} or /cancel. Nothing saved yet.")
    return "\n".join(out)
