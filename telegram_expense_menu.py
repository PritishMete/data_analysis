"""Private chat menus. Only the verified expense handler supplies topic names."""

import math

HOME = [["/help", "/topics", "/expenses"], ["/balance", "/ledgers", "/ledger"], ["/cancel", "/lock"]]

GUIDE = """InsightFlow · Command menu

Access
/expenses or /unlock · Request an email code
/verify CODE · Unlock, or send just the code
/lock · End access and discard the preview

Choose a topic
/topics · Your private topics and the current suggestion
/use Name · Choose a topic or correct a suggestion
/new Name · Create a topic
/use · Resume automatic suggestions

Record a purchase
Send “Spent 80 on lunch” for a preview
Mixed purchase? Reply with each amount in order, like 60, 30. Review both topics before saving.
/expense 80 lunch · Debit
/income 500 refund · Credit
/save REF · Confirm using the latest preview reference
/cancel · Discard the preview

Review and export
/balance · Current balance
/ledgers · Balances by topic
/ledger · Statement and daily closing balances
/sheet · One-use link with a separate email code
/pdf or /image · Send a copy to this chat

Send a CSV or Excel file alone for a summary, or add a question as its caption.
/profile · Reply to your file for a summary
/start · File analysis and privacy guidance
/help · Show this menu"""


class Menu(str):
    """Use the existing protected webhook reply, without registering public commands."""

    def __new__(cls, message, keys):
        obj = super().__new__(cls, message)
        obj.keys = keys
        return obj


def guide():
    return Menu(GUIDE, [
        ["/topics", "/expenses", "/use"],
        ["/balance", "/ledgers", "/ledger"],
        ["/sheet", "/pdf", "/image"],
        ["/cancel", "/lock"],
    ])


def _choices(draft):
    books = draft.get("choices", [])
    return [["Choose " + book for book in books[i:i + 2]]
            for i in range(0, len(books), 2)]


def review(message, draft):
    return Menu(message, _choices(draft) + [["/topics", "/help"], ["/cancel", "/lock"]])


def topic_menu(mapping, selected, draft, page):
    size = 8
    pages = max(1, math.ceil(len(mapping) / size))
    page = min(max(1, page), pages)
    fields = [f"My private topics · {page}/{pages}"]
    buttons = []
    if draft:
        if draft.get("needs_choice"):
            fields.append("Unsaved · " + " or ".join(draft["choices"]))
        else:
            fields.append(f"Unsaved preview · {draft['ledger']}")
        if draft.get("auto"):
            buttons = _choices(draft)
            fields.append("Choose a topic to review the same purchase again. Nothing saved yet.")
        else:
            fields.append("Finish this preview or /cancel before switching.")
    elif selected:
        fields.append(f"Selected · {selected}  ·  /use for automatic topics")
    else:
        fields.append("Automatic suggestions on")
    fields.append("\nSaved topics")
    if not mapping:
        fields.append("None yet. Suggested topics appear here after you save.")
    names = sorted(mapping)[(page - 1) * size:page * size]
    for name in names:
        fields.append(f"/{mapping[name]}  {name}")
    if not draft or draft.get("auto"):
        shortcuts = ["/" + mapping[name] for name in names]
        buttons += [shortcuts[i:i + 2] for i in range(0, len(shortcuts), 2)]
    navigation = [f"/topics {p}" for p in (page - 1, page + 1) if 1 <= p <= pages]
    if navigation:
        buttons.append(navigation)
    fields.append("\n/use Name for a different topic · /help for all commands")
    buttons.append(["/help", "/cancel" if draft else "/balance", "/lock"])
    return Menu("\n".join(fields), buttons)
