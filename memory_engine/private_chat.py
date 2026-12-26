"""Store approved operation summaries only. Never take chat text or row data."""
import base64
import json
import os
import secrets
from typing import Literal

from cryptography.exceptions import InvalidTag
from cryptography.hazmat.primitives.ciphers.aead import AESGCM
from fastapi import APIRouter, Depends, HTTPException, Response
from pydantic import BaseModel, ConfigDict
from sqlalchemy import text

from core.db import get_db
from query_history.routes import _verified_scope

router = APIRouter(prefix="/v2/conversation-memory")


class Summary(BaseModel):
    model_config = ConfigDict(extra="forbid")
    intent: Literal["missing", "shape", "shape_missing", "duplicates", "deduplicate",
                    "median", "mean", "mode", "filter", "sort", "pivot"] | None = None
    note: str | None = None


def encryption(scope):
    try:
        key = base64.b64decode(os.environ["INSIGHTFLOW_MEMORY_KEY"], validate=True)
        if len(key) != 32:
            raise ValueError
    except (KeyError, ValueError):
        raise HTTPException(503, "Memory unavailable.") from None
    return AESGCM(key), json.dumps(["chat-v1", *scope]).encode()


def params(scope):
    return dict(owner=scope[0], workspace=scope[1])


@router.post("", status_code=204)
def remember(item: Summary, scope=Depends(_verified_scope), db=Depends(get_db)):
    if not item.intent and not item.note:
        raise HTTPException(422, "A memory intent or note is required.")
    cipher, aad = encryption(scope)
    nonce = secrets.token_bytes(12)
    payload = json.dumps({'intent': item.intent, 'note': item.note}, ensure_ascii=False).encode()
    blob = nonce + cipher.encrypt(nonce, payload, aad)
    if db.get_bind().dialect.name == "postgresql":
        db.execute(text("SELECT pg_advisory_xact_lock(hashtext(:owner),hashtext(:workspace))"),
                   params(scope))
    db.execute(text("""
        INSERT INTO public.conversation_memory
        (principal_id, workspace_id, intent_label, summary_ciphertext)
        VALUES (:owner,:workspace,'chat-v1',:blob)
    """), {**params(scope), "blob": blob})
    db.commit()


@router.get("")
def recall(response: Response, scope=Depends(_verified_scope), db=Depends(get_db)):
    response.headers["Cache-Control"] = "private, no-store"
    cipher, aad = encryption(scope)
    rows = db.execute(text("""
        SELECT summary_ciphertext FROM public.conversation_memory
        WHERE principal_id=:owner AND workspace_id=:workspace AND intent_label='chat-v1'
        ORDER BY created_at DESC, id DESC LIMIT 100
    """), params(scope)).scalars()
    try:
        result = []
        for b in map(bytes, rows):
            payload = cipher.decrypt(b[:12], b[12:], aad).decode()
            try:
                value = json.loads(payload)
            except json.JSONDecodeError:
                value = {'intent': payload}
            result.append(Summary(**value).model_dump(exclude_none=True))
        return result
    except (InvalidTag, ValueError):
        raise HTTPException(503, "Memory verification failed.") from None


@router.delete("", status_code=204)
def clear(scope=Depends(_verified_scope), db=Depends(get_db)):
    db.execute(text("""
        DELETE FROM public.conversation_memory
        WHERE principal_id=:owner AND workspace_id=:workspace AND intent_label='chat-v1'
    """), params(scope))
    db.commit()
