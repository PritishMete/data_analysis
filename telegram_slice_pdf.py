"""Read-only, reconciled Slice statement preview. No planner or ledger writes."""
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


def _statement(lines):
    index = lines.index(_HEADER)
    amounts = next((v for v in lines[index + 1:index + 5] if "₹" in v), "")
    index = lines.index(amounts, index + 1) - 1
    if not re.fullmatch(_AMOUNT + rf"(?: {_AMOUNT}){{4}}", amounts):
        raise ValueError
    opening, credits, interest, debits, closing = map(_value, amounts.split())
    balance = opening
    incoming = outgoing = earned = Decimal(0)
    rows = []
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


def preview_pdf(data):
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
        return _statement(lines)
    except (ValueError, IndexError, pdf.PdfiumError):
        return "Could not verify this Slice PDF. Send an unlocked text statement up to 2 MB and 10 pages. Nothing saved."
