"""A single INR ledger view for chat, the temporary sheet and attachments."""

import re
from dataclasses import dataclass

from sqlalchemy import text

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

    def data(self):
        net = self.carry
        totals = dict.fromkeys(_TYPES, 0)
        rows = []
        for entry in self.entries:
            amount = int(entry["paise"])
            net += amount
            key = entry["category"]
            totals[key] += amount
            rows.append(
                [
                    entry["occurred"],
                    " ".join(entry["description"].split()),
                    _TYPES[key],
                    money(amount),
                    money(net),
                ]
            )
        spending = -totals[SPENDING]
        summary = [
            ("Opening / prior", self.carry + totals[OPENING]),
            ("Income", totals[INCOME]),
            ("Net transfers", totals[TRANSFER]),
            ("Personal spending", spending),
            ("Net after spending", net),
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
            "source": self.source,
            "summary": [[key, money(n)] for key, n in summary],
            "rows": rows,
        }

    def table(self):
        data = self.data()
        # Narrow enough for a phone. Use full amounts, even when labels must shorten.
        out = [f"Slice  /  {self.source}", "", "Date   Description          INR"]
        for day, label, kind, amount, _ in data["rows"]:
            name = label if len(label) <= 14 else label[:13] + "…"
            out.append(f"{day[5:]}  {name:<14} {amount:>11}")
        out.extend([""] + [f"{k:<20} {v:>11}" for k, v in data["summary"]])
        out.append("\n/sheet   /pdf   /image")
        return Table("\n".join(out))


def saved(db, owner):
    # Window sum before LIMIT keeps the net correct without loading the whole ledger.
    items = db.execute(
        text("""
        SELECT occurred, description, category,
          CASE WHEN kind='income' THEN paise ELSE -paise END AS amount,
          SUM(CASE WHEN kind='income' THEN paise ELSE -paise END) OVER () AS final,
          COUNT(*) OVER () AS size
        FROM personal_finance.entries
        WHERE owner_id=:owner AND category IN (:opening,:transfer,:income,:spending)
        ORDER BY occurred DESC, CASE WHEN category=:opening THEN 1 ELSE 0 END,
                 entry_id DESC LIMIT :cap
    """),
        dict(
            owner=owner,
            opening=OPENING,
            transfer=TRANSFER,
            income=INCOME,
            spending=SPENDING,
            cap=_LIMIT,
        ),
    ).all()
    if not items:
        return None
    entries = [
        dict(
            occurred=str(item.occurred),
            description=item.description,
            category=item.category,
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
    return Ledger(label, entries, carry)


def from_draft(draft):
    entries = draft["entries"]
    carry = 0 if entries[0]["category"] == OPENING else draft["balance"] or 0
    return Ledger("Preview · unsaved", entries, carry, draft.get("total"))
