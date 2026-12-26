import base64
import secrets

from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, text
from sqlalchemy.orm import Session
from sqlalchemy.pool import StaticPool

from memory_engine.private_chat import router, _verified_scope, get_db


def test_scope_and_recall(monkeypatch):
    monkeypatch.setenv("INSIGHTFLOW_MEMORY_KEY", base64.b64encode(secrets.token_bytes(32)).decode())
    engine = create_engine("sqlite://", poolclass=StaticPool, connect_args={"check_same_thread": False})
    app = FastAPI()
    app.include_router(router)
    path = "/v2/conversation-memory"
    with Session(engine) as db, TestClient(app) as client:
        db.execute(text("attach database ':memory:' as public"))
        db.execute(text("""create table public.conversation_memory (
            id integer primary key, principal_id text, workspace_id text,
            intent_label text, summary_ciphertext blob, created_at default CURRENT_TIMESTAMP)"""))
        app.dependency_overrides[get_db] = lambda: db
        assert client.get(path).status_code == 401
        scope = ("one", "a")
        app.dependency_overrides[_verified_scope] = lambda: scope
        assert client.post(path, json={"intent":"median","raw":"private"}).status_code == 422
        for label in ["median", "sort"]:
            assert client.post(path, json={"intent": label}).status_code == 204
        assert b"median" not in db.scalar(text("select summary_ciphertext from public.conversation_memory where id=1"))
        for scope in [("two","a"),("one","b")]:
            assert client.get(path).json() == []
            assert client.delete(path).status_code == 204
        scope = ("one","a")
        assert client.get(path).json() == [{"intent":"sort"},{"intent":"median"}]
        assert client.delete(path).status_code == 204
        assert client.get(path).json() == []
