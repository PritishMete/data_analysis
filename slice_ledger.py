"""A single INR ledger view for chat, the temporary sheet and attachments."""

import re
from dataclasses import dataclass

from sqlalchemy import text

from expense_ledgers import LEDGER_SQL, statement_category
from slice_notes import INCOME, OPENING, SPENDING, TRANSFER, money

_TYPES = {
    OPENING: "Opening",
    INCOME: "Income",
    TRANSFER: "Transfer",
    SPENDING: "Expense",
}
_LIMIT = 30


def export_command(raw):
    query = " ".join(raw.casefold().strip(" .!?").split())
    if (
        re.fullmatch(
            r"(?:please )?(?:(?:give|send|show|share|create|generate)(?: me)? )?(?:(?:a|my|the) )?"
            r"(?:temporary |secure )?(?:(?:ledger|expense|sheet|statement) )?link"
            r"(?: (?:to (?:check |see |view )?|for )(?:my |the )?(?:expenses|ledger|sheet|statement))?(?: please)?",
            query,
        )
        and query != "link"
    ):
        return "sheet"
    if re.fullmatch(
        r"(?:/|(?:(?:show|send|give)(?: me)? )?(?:(?:the|my) )?)"
        r"(?:statement|bank statement|day[ -]end (?:balance|statement)|daily balances?|closing balances?)",
        query,
    ):
        return "ledger"
    match = re.fullmatch(
        r"(?:/|(?:please )?(?:(?:i want|i need|can i get|could i get|would you|can you|could you) )?"
        r"(?:(?:show|send|give|create|make|get|generate|export|open|download|share)(?: me)? )?"
        r"(?:(?:the|a|an|my|this) )?(?:expense |slice )?(?:ledger |sheet )?(?:(?:as|in) (?:an? )?)?)"
        r"(ledger|table|sheet|seat|pdf|image|photo|picture|png)(?: file)?(?: of (?:the |my )?ledger)?(?: please)?",
        query,
    )
    if not match:
        return None
    value = match[1]
    if value in ("ledger", "table"):
        return "ledger"
    if value in ("sheet", "seat"):
        return "sheet"
    return "pdf" if value == "pdf" else "image"


class Table(str):
    """Render this reply with a Telegram preformatted-text entity."""


@dataclass(frozen=True)
class Ledger:
    source: str
    entries: list
    carry: int = 0
    stated: int | None = None
    book: str = "Slice"

    def data(self):
        net = self.carry
        totals = dict.fromkeys(_TYPES, 0)
        rows = []
        day_ends = []
        entries = sorted(
            self.entries, key=lambda e: (e["occurred"], e["category"] != OPENING)
        )
        for index, entry in enumerate(entries):
            amount = int(entry["paise"])
            net += amount
            key = entry["category"]
            totals[key] += amount
            rows.append(
                [
                    entry["occurred"],
                    " ".join(entry["description"].split()),
                    _TYPES[key],
                    money(-amount) if amount < 0 and key != OPENING else "",
                    money(amount) if amount > 0 and key != OPENING else "",
                    money(net),
                ]
            )
            if (
                index + 1 == len(entries)
                or entries[index + 1]["occurred"] != entry["occurred"]
            ):
                day_ends.append(index)
        spending = -totals[SPENDING]
        summary = [
            ("Opening / prior", self.carry + totals[OPENING]),
            ("Income", totals[INCOME]),
            ("Net transfers", totals[TRANSFER]),
            ("Personal spending", spending),
            ("Closing balance", net),
        ]
        if self.stated is not None:
            # A reconciliation figure, never the balance or a new ledger entry.
            plus_spend = net + 2 * spending
            if spending and self.stated != net:
                summary.append(("With spending added", plus_spend))
            summary.extend(
                [("Stated total", self.stated), ("Stated minus net", self.stated - net)]
            )
        return {
            "ledger": self.book,
            "source": self.source,
            "summary": [[key, money(n)] for key, n in summary],
            "rows": rows,
            "day_ends": day_ends,
        }

    def table(self):
        data = self.data()
        # Use a separate line for the description so the figures align on phones.
        header = [f"{self.book}  /  {self.source}", "", "     Debit     Credit     Balance"]
        out = []
        closing = []
        for i, (day, label, kind, debit, credit, balance) in enumerate(data["rows"]):
            if i == 0 or day != data["rows"][i - 1][0]:
                out.append(day)
            name = label if len(label) <= 28 else label[:27] + "…"
            out.extend([name, f"{debit or '–':>10} {credit or '–':>10} {balance:>11}"])
            if i in data["day_ends"]:
                out.append(f"Day close {balance:>23}\n")
                closing.append(f"{day}  {balance:>19}")
        footer = [""] + [f"{k:<20} {v:>12}" for k, v in data["summary"]]
        footer.append("\n/sheet   /pdf   /image")
        result = "\n".join(header + out + footer)
        # Keep every closing figure and all command links when a long list would
        # be cut off by the webhook. Full transaction columns remain in exports.
        if len(result.encode("utf-16-le")) // 2 > 3100:
            result = "\n".join(
                header[:2]
                + ["Date                 Day close"]
                + closing
                + ["Full debit and credit rows in /sheet."]
                + footer
            )
        return Table(result)


def saved(db, owner, book="Slice"):
    # Window sum before LIMIT keeps the net correct without loading the whole ledger.
    items = db.execute(
        text(f"""
        SELECT occurred, description, category,
          CASE WHEN kind='income' THEN paise ELSE -paise END AS amount,
          SUM(CASE WHEN kind='income' THEN paise ELSE -paise END) OVER () AS final,
          COUNT(*) OVER () AS size
        FROM personal_finance.entries
        WHERE owner_id=:owner AND {LEDGER_SQL}=:book
        ORDER BY occurred DESC, CASE WHEN category=:opening THEN 1 ELSE 0 END,
                 entry_id DESC LIMIT :cap
    """),
        dict(
            owner=owner,
            opening=book + " / Opening",
            book=book,
            cap=_LIMIT,
        ),
    ).all()
    if not items:
        return None
    entries = [
        dict(
            occurred=str(item.occurred),
            description=item.description,
            category=statement_category(book, item.category, item.amount),
            paise=int(item.amount),
        )
        for item in reversed(items)
    ]
    carry = int(items[0].final) - sum(e["paise"] for e in entries)
    label = (
        f"Saved · last {_LIMIT} of {items[0].size}"
        if items[0].size > _LIMIT
        else "Saved entries"
    )
    return Ledger(label, entries, carry, book=book)


def from_draft(draft):
    entries = draft["entries"]
    carry = 0 if entries[0]["category"] == OPENING else draft["balance"] or 0
    return Ledger("Preview · unsaved", entries, carry, draft.get("total"), draft.get("ledger", "Slice"))
