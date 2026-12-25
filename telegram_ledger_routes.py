
import re

from expense_ledgers import RESERVED, ledger_name

_LABEL = r"[a-z][a-z0-9 -]{0,23}"
_ACTIONS = {"statement": "ledger", "table": "ledger", "link": "sheet"}


def route_ledger(raw):
    """Return a named request before the generic expense or file planner."""
    line = raw.strip().rstrip(".?!").strip()
    flags = re.I
    if re.fullmatch(r"/topics(?: \d{1,6})?", line, flags):
        return line, "/topics", None
    if re.fullmatch(r"(?:(?:show|send|give) (?:me )?)?(?:(?:my|the|all) )?(?:topics|categories)", line, flags):
        return "/topics", "/topics", None
    if re.fullmatch(r"Choose .{1,24}", line, flags):
        return line, "choose_topic", None
    if line.lower() == "/use":
        return "/use", "resume_auto", None
    if re.fullmatch(r"/ledgers|(?:show (?:me )?)?(?:my |all )?(?:ledgers|balances)", line, flags):
        return "/ledgers", "/ledgers", None
    if re.fullmatch(r"(?:show (?:me )?|check |what(?:'s| is) )?(?:my |your |the |current |entered )*balance", line, flags):
        return "/balance", "/balance", None

    def target(name, action="use", body=""):
        try:
            book = ledger_name(name)
        except ValueError:
            return raw, "invalid_ledger", None
        command = "/" + _ACTIONS.get(action.lower(), action.lower())
        return (command + " " + body).strip(), command, book

    # Resolve shortcuts only inside the unlocked account, never from a global list.
    shortcut = re.fullmatch(r"/([a-z][a-z0-9_]{0,31})(?:\s+(.+))?", raw, flags | re.S)
    if shortcut and shortcut[1].lower() not in RESERVED:
        body = (shortcut[2] or "").strip()
        slug = "/" + shortcut[1].lower()
        if not body:
            return "/use", "/use", slug
        if body.lower() in {"statement", "balance", "ledger", "pdf", "image", "sheet"}:
            command = "/" + _ACTIONS.get(body.lower(), body.lower())
            return command, command, slug
        return "/note " + body, "/note", slug

    match = re.fullmatch(rf"(?:for |use |switch to )?(?:my )?({_LABEL}) account", line, flags)
    if match:
        return target(match[1])

    # Slash commands with a name are unambiguous. A numeric argument alone
    # must never turn a purchase into an export.
    match = re.fullmatch(r"/(use|balance|ledger|pdf|image|sheet)\s+(.+)", line, flags)
    if match and (match[1].lower() == "use" or re.fullmatch(_LABEL, match[2], flags)):
        return target(match[2], match[1])
    match = re.fullmatch(r"/new\s+(.+)", line, flags)
    if match:
        return target(match[1])
    if re.match(r"^/(?:use|new)\b", line, flags):
        return raw, "invalid_ledger", None

    match = re.fullmatch(
        r"(?:(?:please |i want to )?(?:create|make|add|start|open) (?:a |my )?(?:new )?)?"
        r"(?:topic|ledger)(?: called| named| for)?[ :]+(.+)", line, flags,
    )
    if match and not re.match(r"^(?:as |in |link$|pdf$|image$)", match[1], flags):
        return target(match[1])
    match = re.fullmatch(
        r"(?:please )?(?:create|start|make) (?:a |my )?(?:new )?(.+?) (?:ledger|topic)",
        line, flags,
    )
    if match:
        return target(match[1])
    match = re.fullmatch(rf"(?:use|switch to|for) (?:my )?({_LABEL})", line, flags)
    if match and match[1].lower() not in {"expenses", "ledger", "sheet", "seat", "pdf", "image", "statement"}:
        return target(match[1])
    match = re.fullmatch(
        r"(?:(?:please |i want to )?(?:create|make|start) (?:a |my )?(?:new )?)?"
        r"([a-z][a-z0-9 -]*? expenses?)", line, flags,
    )
    if match and not re.match(r"^(?:show|list|what|how|my|all|check|open|total)\b", match[1], flags):
        return target(match[1])
    match = re.fullmatch(
        rf"(?:(?:please )?(?:show|send|give|check|open)(?: me)? )?(?:my |the )?"
        rf"({_LABEL}?) (balance|statement|ledger|table|sheet|link|pdf|image)(?: please)?",
        line, flags,
    )
    if match and match[1].lower() not in {"my", "the", "a", "an", "show", "show me", "send", "send me", "give me", "expense", "temporary", "secure", "ledger", "statement", "day end", "day-end", "daily", "closing", "current", "sheet", "i want", "i need"}:
        return target(match[1], match[2])
    match = re.fullmatch(
        rf"(?:(?:show|send|give)(?: me)? )?(?:my |the )?(balance|statement|ledger|sheet|pdf|image) (?:for|of) (?:my )?({_LABEL})",
        line, flags,
    )
    if match and match[2].lower() not in {"ledger", "statement", "expenses", "sheet"}:
        return target(match[2], match[1])
    # A colon or an explicit topic header separates the name from a note.
    # Preserve unlabelled date ranges and "Opening balance" in multiline notes.
    header = re.fullmatch(r"(for )?([a-z][a-z0-9 -]*?)(:|\n)\s*(.*)", raw, flags | re.S)
    if header:
        title = header[2].strip()
        if title.lower() in {"total", "opening balance", "closing balance", "balance", "date", "amount"}:
            return None
        if header[1] or header[3] == ":" or re.search(r" (?:expenses?|statement)$", title, flags):
            name = re.sub(r" statement$", "", title, flags=flags)
            return target(name, "note", header[4]) if header[4] else target(name)
    match = re.fullmatch(r"([a-z][a-z -]*? expenses?)\s+([+-]?\s*\d.*)", raw, flags | re.S)
    if match:
        return target(match[1], "note", match[2])
    return None
