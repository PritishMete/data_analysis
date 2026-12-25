"""Reconciled Slice statement. Plain uploads remain read-only."""
import re
from datetime import datetime
from decimal import Decimal

from slice_ledger import Table

_AMOUNT = r"-?₹\d[\d,]{0,18}(?:\.\d{1,2})?"
_DATE = r"\d\d [A-Za-z]{3} '\d\d"
_ROW = re.compile(rf"({_DATE}) (.+?) \S+ ({_AMOUNT}) ({_AMOUNT})")
_HEADER = "Opening balance Total credits Interest earned Total debits Closing balance"


def _value(raw):
    return Decimal(raw.replace("₹", "").replace(",", ""))


def _statement(lines, *, records=False):
    index = lines.index(_HEADER)
    amounts = next((v for v in lines[index + 1:index + 5] if "₹" in v), "")
    index = lines.index(amounts, index + 1) - 1
    if not re.fullmatch(_AMOUNT + rf"(?: {_AMOUNT}){{4}}", amounts):
        raise ValueError
    opening, credits, interest, debits, closing = map(_value, amounts.split())
    balance = opening
    incoming = outgoing = earned = Decimal(0)
    rows = []
    entries = []
    for line in lines[index + 2:]:
        if "₹" not in line:
            continue
        match = _ROW.fullmatch(line)
        if not match:
            raise ValueError
        day, detail, amount, after = match.groups()
        date = datetime.strptime(day, "%d %b '%y")
        change = _value(amount)
        balance += change
        if balance != _value(after):
            raise ValueError
        if detail.startswith("Daily interest cr."):
            label = "Interest"
            earned += change
        elif detail == "Transfer to savings":
            label = "Savings"
        elif detail == "Add money":
            label = "Add money"
        elif detail == "Transfer to Emergency fund atom":
            label = "Emergency"
        else:
            label = "Transfer" if detail.startswith("Transfer") else "Other"
        if records:
            if not entries and opening:
                entries.append((date.date(), "Opening balance", "Opening", int(opening * 100)))
            if entries and date.date() < entries[-1][0]:
                raise ValueError
            category = ("Transfer" if label in {"Savings", "Emergency", "Transfer", "Add money"}
                        else "Income" if change > 0 else "Spending")
            description = {"Savings": "Transfer to savings", "Emergency": "Transfer to Emergency fund atom"}.get(label, label)
            entries.append((date.date(), description, category, int(change * 100)))
        debit = credit = "-"
        if change < 0:
            outgoing -= change
            debit = f"{-change:.2f}"
        else:
            incoming += change
            credit = f"{change:.2f}"
        rows.append(f"{date:%d/%m/%y} {label:<9} {debit:>10} {credit:>10} {balance:>12.2f}")
    if not rows or (incoming, earned, outgoing, balance) != (credits + interest, interest, debits, closing):
        raise ValueError
    if records:
        if (len(entries) > 500 or entries[0][0].replace(day=1) != entries[-1][0].replace(day=1)
                or any(not 1 <= abs(e[3]) <= 99999999999 for e in entries)):
            raise ValueError
        return entries, len(rows), int(closing * 100)
    result = "\n".join([
        f"Slice · INR · Opening {opening:.2f}",
        "Date     Details        Debit     Credit      Balance",
        *rows,
        f"Debits {debits:.2f} · Credits {incoming:.2f} incl. interest {interest:.2f}",
        f"Closing {balance:.2f} · {len(rows)} transactions",
        "Transfers are not proof of spending. Nothing saved.",
    ])
    if len(result) > 3500:
        return "Statement too long for one message. Send a shorter date range. Nothing saved."
    return Table(result)


def preview_pdf(data, *, records=False):
    import pypdfium2 as pdf

    try:
        if not data.startswith(b"%PDF-") or len(data) > 2_000_000:
            raise ValueError
        lines = []
        with pdf.PdfDocument(data) as doc:
            if not 1 <= len(doc) <= 10:
                raise ValueError
            for page in doc:
                text = page.get_textpage()
                try:
                    if text.count_chars() > 20000:
                        raise ValueError
                    lines.extend(" ".join(s.split()) for s in text.get_text_bounded().splitlines() if s.strip())
                finally:
                    text.close()
                    page.close()
        return _statement(lines, records=records)
    except (ValueError, IndexError, pdf.PdfiumError):
        return "Could not verify this Slice PDF. Send an unlocked text statement up to 2 MB and 10 pages. Nothing saved."


def import_statement(engine, msg, schedule):
    import os
    import time
    from uuid import uuid4, UUID

    from sqlalchemy import text
    from expense_ledgers import ensure_topic
    from slice_notes import slice_state, money
    from telegram_expenses import _access, _chat_grant, _renew_chat, _test_start, _WINDOW
    from telegram_private import _download

    doc = msg["document"]
    if (os.getenv("TELEGRAM_ALLOW_FILES") != "1" or not isinstance(doc, dict)
            or not str(doc.get("file_name", "")).lower().endswith(".pdf")
            or type(doc.get("file_size")) is not int or not 0 < doc["file_size"] <= 2_000_000
            or not re.fullmatch(r"[\w-]{1,512}", doc.get("file_id", ""), re.ASCII)):
        return "Use an unlocked Slice PDF up to 2 MB. Nothing saved."
    parsed = preview_pdf(_download(doc), records=True)
    if isinstance(parsed, str):
        return parsed
    entries, count, closing = parsed
    with engine.begin() as db:
        row = _access(db)
        now = int(time.time())
        if (not row or not _chat_grant(row) or row.grant_expires <= now
                or msg["date"] < (_test_start(row) or row.grant_expires - _WINDOW)):
            return "Unlock with /expenses first, then resend with caption Import Slice."
        if row.draft:
            return "A preview is pending. Save or /cancel it before importing."
        owner = row.owner_id
        db.execute(text("SELECT 1 FROM personal_finance.unlocks WHERE owner_id=:owner FOR UPDATE"),
                   {"owner": owner})
        if slice_state(db, owner, "Slice")[0] is not None:
            return "Slice already contains entries. Nothing imported."
        month = entries[0][0].replace(day=1)
        from datetime import timedelta
        end = (month + timedelta(days=32)).replace(day=1)
        existing = db.scalar(text("""SELECT count(*) FROM personal_finance.entries
            WHERE owner_id=:owner AND occurred>=:start AND occurred<:end"""),
            {"owner": owner, "start": month, "end": end})
        if existing + len(entries) > 5000:
            return "Month too full. Nothing imported."
        # UUIDv8 custom layout: a random batch prefix and ordered 16-bit row suffix.
        prefix = uuid4().hex
        prefix = prefix[:12] + "8" + prefix[13:28]
        db.execute(text("""INSERT INTO personal_finance.entries
            (owner_id,entry_id,occurred,kind,category,description,paise,ledger)
            VALUES (:owner,:entry,:day,:kind,:category,:description,:value,'Slice')"""), [
                dict(owner=owner, entry=str(UUID(prefix + f"{i:04x}")), day=day,
                     kind="income" if value > 0 else "expense", category="Slice / " + category,
                     description=description, value=abs(value))
                for i, (day, description, category, value) in enumerate(entries)
            ])
        ensure_topic(db, owner, "Slice")
        if slice_state(db, owner, "Slice")[0] != closing:
            raise RuntimeError("Statement reconciliation failed")
        _renew_chat(db, row, now, schedule)
    return f"Imported {count} transactions into My expenses · Slice. Closing balance {money(closing)}."
