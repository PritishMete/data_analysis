
import re

from expense_ledgers import ledger_name

_LABEL = r"[a-z][a-z0-9 -]{0,23}"
_BUILTIN = r"slice|bank|personal|picnic"
_ACTIONS = {"statement": "ledger", "table": "ledger", "link": "sheet"}


def route_ledger(raw):
    """Return a named request before the generic expense or file planner."""
    line = raw.strip().rstrip("?!").strip()
    flags = re.I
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

    match = re.fullmatch(rf"(?:for |use |switch to )?(?:my )?({_BUILTIN}) account", line, flags)
    if match:
        return target(match[1])

    # Slash commands with a name are unambiguous. A numeric argument alone
    # must never turn a purchase into an export.
    match = re.fullmatch(r"/(use|balance|ledger|pdf|image|sheet)\s+(.+)", line, flags)
    if match and (match[1].lower() == "use" or re.fullmatch(_LABEL, match[2], flags)):
        return target(match[2], match[1])
    if re.match(r"^/use\b", line, flags):
        return raw, "invalid_ledger", None

    match = re.fullmatch(rf"(?:use|switch to|for) (?:my )?({_LABEL})", line, flags)
    if match and match[1].lower() not in {"expenses", "ledger", "sheet", "seat", "pdf", "image", "statement"}:
        return target(match[1])
    match = re.fullmatch(
        rf"(?:(?:please )?(?:show|send|give|check|open)(?: me)? )?(?:my |the )?"
        rf"({_BUILTIN}|{_LABEL}?) (balance|statement|ledger|table|sheet|link|pdf|image)(?: please)?",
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
    match = re.fullmatch(rf"(?:for\s+)?({_LABEL})(?::|\n)\s*(.*)", raw, flags | re.S)
    if match and (match[1].lower() in {"slice", "bank", "personal", "picnic", "bank statement"} or
                  raw.lower().startswith("for ")):
        name = "Bank" if match[1].lower() == "bank statement" else match[1]
        return target(name, "note", match[2]) if match[2] else target(name)
    match = re.fullmatch(rf"/?({_BUILTIN})(?:\s+(.+))?", raw, flags | re.S)
    if match:
        if not match[2]:
            return target(match[1])
        if re.fullmatch("statement|ledger|table|balance|sheet|image|pdf", match[2], flags):
            return target(match[1], match[2])
        return target(match[1], "note", match[2])
    return None
