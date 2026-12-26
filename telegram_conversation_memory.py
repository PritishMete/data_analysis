"""Encrypted, owner-scoped Telegram conversation notes (latest 100)."""
import base64
import json
import time
import re
import logging
from cryptography.fernet import Fernet, InvalidToken
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError

def _cipher(owner):
    from telegram_expenses import _mac
    return Fernet(base64.urlsafe_b64encode(_mac("conversation-memory", str(owner))))


def save(db, owner, note, *, private=False):
    note = note.strip()
    if not note or len(note) > 4096 or re.search(
        r"(?i)\b(?:otp|password|passcode|token|secret|verify|verification code|api key)\b|https?://|(?:\d[ -]?){6,}", note
    ):
        return False
    payload = json.dumps({"note": note, "private": private}).encode()
    token = _cipher(owner).encrypt(payload).decode()
    db.execute(text("""INSERT INTO personal_finance.telegram_conversation_memory
        (owner_id, ciphertext) VALUES (:owner, :ciphertext)"""),
        {"owner": owner, "ciphertext": token})
    db.execute(text("""DELETE FROM personal_finance.telegram_conversation_memory
        WHERE owner_id=:owner AND id NOT IN (
          SELECT id FROM personal_finance.telegram_conversation_memory
          WHERE owner_id=:owner ORDER BY id DESC LIMIT 100)"""), {"owner": owner})
    return True


def recall(db, owner, *, unlocked=False):
    cipher = _cipher(owner)
    rows = db.execute(text("""SELECT ciphertext FROM personal_finance.telegram_conversation_memory
        WHERE owner_id=:owner ORDER BY id DESC LIMIT 100"""), {"owner": owner})
    notes = []
    for token in rows.scalars():
        data = json.loads(cipher.decrypt(token))
        if unlocked or not data.get("private", False):
            notes.append(data["note"])
    return notes


def clear(db, owner):
    db.execute(text("DELETE FROM personal_finance.telegram_conversation_memory WHERE owner_id=:owner"),
               {"owner": owner})


def _lookup(q, notes):
    if not notes:
        return "No saved conversation memory available. Unlock /expenses for private questions."
    match = re.fullmatch(r"/memory\s+(\d{1,3})", q)
    if match:
        index = int(match[1])
        return notes[index-1] if 1 <= index <= len(notes) else "No such message. Use /memory."
    if q in {"/memory", "memory", "show memory"}:
        return (f"Saved memory ({len(notes)}). Use /memory 1 for the newest message.\n" +
                "\n".join(f"{i}. {n[:145]}" for i, n in enumerate(notes[:20], 1)))
    if re.search(r"\b(first|oldest)\b", q):
        return "Oldest available message: " + notes[-1]
    if re.search(r"\b(previous|last|latest)\b", q):
        return "Previous message: " + notes[0]
    terms = set(re.findall(r"\w+", q)) - set(
        "what which did do i you my me we tell ask remember to the was is a about earlier say said recall can that".split())
    ranked = [(len(terms.intersection(re.findall(r"\w+", n.casefold()))), n) for n in notes]
    score, note = max(ranked, key=lambda pair: pair[0])
    if terms and not score:
        return "No matching message found. Try /memory."
    return "You said: " + note


def handle_memory(engine, msg, expense):
    from telegram_expenses import _access, _chat_grant, _test_start, _WINDOW

    raw = str(msg.get("text") or "").strip()
    q = raw.casefold().strip(" .?!")
    if not q or msg.get("document") or (msg.get("reply_to_message") or {}).get("document"):
        return None
    forget = q in {"/forget-memory", "/forget_memory", "forget memory", "clear memory"}
    lookup = bool(re.fullmatch(r"/memory(?:\s+\d{1,3})?|memory|show memory", q)
                  or re.match(r"^(?:recall |do you remember\b|what (?:did i (?:say|ask|tell)|(?:was|is) my (?:first|last|previous|oldest) )|what .*did i .*remember)", q))
    explicit = q.startswith("remember ")
    requested = forget or lookup or explicit
    if not requested and (expense or q.startswith("/") or raw.isdigit()):
        return None
    try:
        with engine.begin() as db:
            # Locks the verified pairing through write and prune, serializing concurrent updates.
            row = _access(db)
            if not row:
                return "Memory requires a paired account." if requested else None
            active = (_chat_grant(row) and int(time.time()) < row.grant_expires
                      and msg["date"] >= (_test_start(row) or row.grant_expires - _WINDOW))
            if forget:
                if not active:
                    return "Unlock /expenses before clearing all memory."
                clear(db, row.owner_id)
                return "Telegram conversation memory cleared."
            if lookup:
                return _lookup(q, recall(db, row.owner_id, unlocked=active))
            if expense and not active:
                return "Unlock /expenses before saving that note." if explicit else None
            stored = save(db, row.owner_id, raw, private=expense)
            if explicit:
                return "Memory saved." if stored else "Skipped sensitive or oversized text."
    except (SQLAlchemyError, InvalidToken, ValueError, KeyError):
        logging.getLogger(__name__).warning("telegram_memory result=unavailable")
        if requested:
            return "Conversation memory unavailable. Try again later."
    return None


def remember_question(db, row, raw):
    if raw.casefold() in {"/forget", "forget context", "clear context", "undo filter", "go back"}:
        return
    try:
        with db.begin_nested():
            save(db, row.owner_id, raw, private=True)
    except SQLAlchemyError:
        logging.getLogger(__name__).warning("telegram_memory result=unavailable")
