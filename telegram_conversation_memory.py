"""Encrypted, owner-scoped Telegram conversation notes (latest 100)."""
import base64
import json
import time
from cryptography.fernet import Fernet, InvalidToken
from sqlalchemy import text
from sqlalchemy.exc import SQLAlchemyError

def _cipher(owner):
    from telegram_expenses import _mac
    return Fernet(base64.urlsafe_b64encode(_mac("conversation-memory", str(owner))))

def save(engine, owner, note):
    note = str(note).strip()[:2000]
    if not note:
        return False
    token = _cipher(owner).encrypt(json.dumps({"note": note, "saved_at": int(time.time())}).encode()).decode()
    try:
        with engine.begin() as db:
            db.execute(text("INSERT INTO personal_finance.telegram_conversation_memory(owner_id, ciphertext) VALUES (:owner, :ciphertext)"), {"owner": owner, "ciphertext": token})
            db.execute(text("""DELETE FROM personal_finance.telegram_conversation_memory
            WHERE owner_id=:owner AND id NOT IN (
              SELECT id FROM personal_finance.telegram_conversation_memory
              WHERE owner_id=:owner ORDER BY created_at DESC, id DESC LIMIT 100)"""), {"owner": owner})
    except SQLAlchemyError:
        return False
    return True

def recall(engine, owner):
    try:
        with engine.begin() as db:
            rows = db.execute(text("SELECT ciphertext FROM personal_finance.telegram_conversation_memory WHERE owner_id=:owner ORDER BY created_at DESC, id DESC LIMIT 100"), {"owner": owner}).scalars().all()
    except SQLAlchemyError:
        return []
    result = []
    for token in rows:
        try:
            result.append(json.loads(_cipher(owner).decrypt(token).decode())["note"])
        except (InvalidToken, ValueError, KeyError, TypeError):
            continue
    return result

def clear(engine, owner):
    try:
        with engine.begin() as db:
            db.execute(text("DELETE FROM personal_finance.telegram_conversation_memory WHERE owner_id=:owner"), {"owner": owner})
    except SQLAlchemyError:
        return
