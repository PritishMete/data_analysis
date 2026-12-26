import os

from sqlalchemy import create_engine, text
from sqlalchemy.pool import StaticPool

from telegram_conversation_memory import clear, recall, save


def memory_db():
    engine = create_engine("sqlite://", connect_args={"check_same_thread": False}, poolclass=StaticPool)
    with engine.begin() as db:
        db.execute(text("ATTACH DATABASE ':memory:' AS personal_finance"))
        db.execute(text("""
            CREATE TABLE personal_finance.telegram_conversation_memory (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                owner_id TEXT NOT NULL,
                ciphertext TEXT NOT NULL,
                created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
            )
        """))
    return engine


def test_memory_is_encrypted_and_keeps_latest_100(monkeypatch):
    monkeypatch.setenv("TELEGRAM_WEBHOOK_SECRET", "a" * 32)
    engine = memory_db()
    owner = "owner-1"

    assert save(engine, owner, "private balance note")
    with engine.begin() as db:
        ciphertext = db.execute(text("SELECT ciphertext FROM personal_finance.telegram_conversation_memory")).scalar_one()
    assert "private balance note" not in ciphertext
    assert recall(engine, owner) == ["private balance note"]

    for index in range(105):
        assert save(engine, owner, f"note-{index}")
    notes = recall(engine, owner)
    assert len(notes) == 100
    assert notes[0] == "note-104"
    assert "private balance note" not in notes

    clear(engine, owner)
    assert recall(engine, owner) == []


def test_memory_is_owner_scoped(monkeypatch):
    monkeypatch.setenv("TELEGRAM_WEBHOOK_SECRET", "b" * 32)
    engine = memory_db()
    assert save(engine, "owner-a", "A only")
    assert save(engine, "owner-b", "B only")
    assert recall(engine, "owner-a") == ["A only"]
    assert recall(engine, "owner-b") == ["B only"]
