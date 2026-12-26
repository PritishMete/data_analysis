from tests.test_telegram_expenses import chat, unlock  # noqa: F401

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
    with memory_db().begin() as engine:
        owner = "owner-1"

        assert save(engine, owner, "private balance note")
        ciphertext = engine.execute(text("SELECT ciphertext FROM personal_finance.telegram_conversation_memory")).scalar_one()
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
    with memory_db().begin() as engine:
        assert save(engine, "owner-a", "A only")
        assert save(engine, "owner-b", "B only")
        assert recall(engine, "owner-a") == ["A only"]
        assert recall(engine, "owner-b") == ["B only"]

def install(db):
    with db.begin() as c:
        c.exec_driver_sql("""CREATE TABLE personal_finance.telegram_conversation_memory (
            id INTEGER PRIMARY KEY, owner_id TEXT NOT NULL CHECK(length(owner_id)=36),
            ciphertext TEXT NOT NULL)""")


def test_webhook_memory(chat, monkeypatch):
    app, mail, db, owner = chat
    install(db)
    send = app.chat
    monkeypatch.setenv("TELEGRAM_OWNER_TEST_MODE", "all")
    assert "saved" in send("remember test label Myntra blue")
    send("My favourite colour is green")
    assert "Myntra blue" in send("What test label did I ask you to remember?")
    assert "green" in send("/memory 1")
    assert "green" in send("What did I say about colour?")
    unlock(send, mail)
    send("Show Slice debits under 250")
    assert "debits" in send("/memory")
    send("/lock")
    assert "debits" not in send("/memory")
    with db.begin() as c:
        assert len(recall(c, owner, unlocked=True)) == 3
    assert "Unlock" in send("/forget_memory")


def test_missing_memory_table(chat):
    send = chat[0].chat
    for command in ("remember something", "/memory"):
        assert "unavailable" in send(command)
    unlock(send, chat[1])
    assert "unavailable" in send("/forget_memory")


def test_rolling_webhook_history(chat, monkeypatch):
    app, _, db, owner = chat
    install(db)
    send = app.chat
    monkeypatch.setenv("TELEGRAM_OWNER_TEST_MODE", "all")
    for index in range(101):
        send("My label is " + "x" * (index + 1))
    assert send("/memory 100") == "My label is xx"
    assert send("/memory 1") == "My label is " + "x" * 101
    assert send("What was my first message?") == "Oldest available message: My label is xx"
    assert "Skipped" in send("remember password abc")
    with db.begin() as c:
        assert len(recall(c, owner)) == 100
        c.exec_driver_sql("UPDATE personal_finance.telegram_access SET binding='invalid'")
    assert "paired account" in send("/memory")
