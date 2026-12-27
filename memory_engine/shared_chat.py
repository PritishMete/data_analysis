"""Private shared chat. Only verified web requests and the authenticated webhook enter here."""
import hashlib
import hmac
import json
import os
import re
import secrets
import time
from datetime import datetime, timezone
from typing import Literal
from uuid import UUID, uuid4

from fastapi import APIRouter, Depends, HTTPException, Request, Response
from pydantic import BaseModel, ConfigDict, Field
from sqlalchemy import text
from sqlalchemy.orm import Session

import telegram_nvidia as ai
from core.db import engine
from memory_engine.private_chat import encryption
from query_history.routes import _verified_scope

router = APIRouter(prefix="/v2/shared-chat")
WHERE = "principal_id=:p AND workspace_id=:w"
STORE = "principal_id=:key AND workspace_id='shared:v1' AND intent_label='shared-v1'"
CLEAR = "challenge=NULL, candidate=NULL, proof=NULL, expires=NULL"
STALE = "Conversation changed. Refresh before continuing."


class Action(BaseModel):
    model_config = ConfigDict(extra="forbid")
    action: Literal["open", "send", "reset", "new", "switch", "challenge", "confirm", "unlink"]
    conversation: UUID | None = None
    target: UUID | None = None
    request_id: UUID | None = None
    message: str = Field(default="", max_length=2000)
    proof: str = Field(default="", max_length=64)


def digest(value):
    return hashlib.sha256(value.encode()).hexdigest()


def lock(db, key):
    if db.dialect.name == "postgresql" and not db.scalar(
        text("SELECT pg_try_advisory_xact_lock(hashtextextended(:key, 0))"), {"key": key}
    ):
        raise HTTPException(409, "Chat busy. Retry shortly.")


def check_access(db, scope, expected_subject):
    from firebase_authz.supabase_provider import authorization_context
    if not expected_subject:
        raise HTTPException(403, "Access denied.")
    # Serialize against identity, membership and account changes until the operation commits.
    guard = ""
    if db.dialect.name == "postgresql":
        guard = " FOR SHARE OF b, u"
    subject = db.scalar(text("""SELECT b.provider_subject FROM identity_bindings b
        JOIN auth.users u ON CAST(u.id AS TEXT)=b.provider_subject
        WHERE b.provider='supabase' AND b.principal_id=:p AND b.status='active'
          AND b.provider_subject=:subject
          AND u.email_confirmed_at IS NOT NULL AND u.deleted_at IS NULL
          AND (u.banned_until IS NULL OR u.banned_until <= now())""" + guard),
        {"p": scope[0], "subject": expected_subject})
    if not subject:
        raise HTTPException(403, "Access denied.")
    if guard and not db.scalar(text("""SELECT 1 FROM organization_members m
            JOIN workspaces w ON w.workspace_id=m.workspace_id AND w.organization_id=m.organization_id
            JOIN organizations o ON o.organization_id=m.organization_id
            WHERE m.principal_id=:p AND m.workspace_id=:w
              AND m.status='active' AND w.status='active' AND o.status='active'
            FOR SHARE OF m,w,o"""), {"p": scope[0], "w": scope[1]}):
        raise HTTPException(403, "Access denied.")
    with Session(bind=db) as session:
        ctx = authorization_context({"provider": "supabase", "sub": subject, "email_verified": True}, scope[1], session=session)
    if (not ctx.get("workspace_authorized") or ctx.get("principal_id") != scope[0]
            or ctx.get("workspace_id") != scope[1] or "analysis.run" not in ctx.get("permissions", [])):
        raise HTTPException(403, "Access denied.")


def thread(db, scope, action, source, sender=None, update=None, *, subject=None):
    params = dict(p=scope[0], w=scope[1])
    key = "shared:" + digest(json.dumps(scope))
    lock(db, key)
    if source == "web":
        db.execute(text("INSERT INTO private.chat_links(principal_id,workspace_id) "
                        "VALUES (:p,:w) ON CONFLICT DO NOTHING"), params)
    row = db.execute(text("SELECT * FROM private.chat_links WHERE " + WHERE), params).mappings().one()
    if source == "telegram":
        if row["binding"] != sender:
            raise HTTPException(403)
        if action.action == "unlink":
            # Revoked senders may disconnect only. Never load their history.
            db.execute(text("UPDATE private.chat_links SET binding=NULL, subject_id=NULL, "
                            "revoked=false, " + CLEAR + " WHERE " + WHERE), params)
            return {"linked": False}
        if row["revoked"]:
            raise HTTPException(403, "Access denied.")
        check_access(db, scope, row["subject_id"])
        # A revocation may have committed while the authorization rows were locked.
        if not db.scalar(text("SELECT 1 FROM private.chat_links WHERE " + WHERE +
                              " AND binding=:sender AND subject_id=:subject AND NOT revoked"),
                         dict(params, sender=sender, subject=row["subject_id"])):
            raise HTTPException(403, "Access denied.")
    cipher, aad = encryption(("shared-v1", *scope))
    blob = db.scalar(text("SELECT summary_ciphertext FROM public.conversation_memory WHERE " + STORE),
                     {"key": key})
    state = json.loads(cipher.decrypt(bytes(blob[:12]), bytes(blob[12:]), aad)) if blob else {
        "conversation": str(uuid4()), "messages": [], "seen": []
    }
    op = action.action
    if source == "web" and op != "open" and str(action.conversation) != state["conversation"]:
        raise HTTPException(409, STALE)
    def active():
        return [m for m in state["messages"] if m["conversation"] == state["conversation"]]

    def threads():
        return list(dict.fromkeys([state["conversation"]] +
                    [m["conversation"] for m in reversed(state["messages"])]))

    linked = bool(row["binding"])
    extra = {}
    dirty = not blob
    if op == "challenge":
        if linked:
            raise HTTPException(409, "Unlink first.")
        code = secrets.token_urlsafe(24)
        db.execute(text("UPDATE private.chat_links SET subject_id=:subject, revoked=false, challenge=:hash, candidate=NULL, proof=NULL, "
                        "expires=:until WHERE " + WHERE),
                   dict(params, subject=subject, hash=digest(code), until=int(time.time()) + 300))
        extra["challenge"] = code
    elif op == "confirm":
        if (linked or row["revoked"] or not subject or subject != row["subject_id"]
                or not row["candidate"] or not row["proof"] or row["expires"] <= time.time()
                or not hmac.compare_digest(row["proof"], digest(action.proof))):
            raise HTTPException(403, "Invalid or expired confirmation.")
        lock(db, row["candidate"])
        db.execute(text("UPDATE private.chat_links SET binding=candidate, " + CLEAR + " WHERE " + WHERE), params)
        db.execute(text("UPDATE private.chat_links SET " + CLEAR + " WHERE candidate=:id"),
                   {"id": row["candidate"]})
        linked = True
    elif op == "unlink":
        db.execute(text("UPDATE private.chat_links SET binding=NULL, subject_id=NULL, revoked=false, " + CLEAR + " WHERE " + WHERE), params)
        linked = False
    elif op == "switch":
        if str(action.target) not in threads():
            raise HTTPException(404, "Unknown conversation.")
        state["conversation"] = str(action.target)
        dirty = True
    elif op in ("reset", "new"):
        if op == "reset":
            state["messages"] = [m for m in state["messages"]
                                 if m["conversation"] != state["conversation"]]
        state["conversation"] = str(uuid4())
        dirty = True
    elif op == "send":
        prompt = action.message.strip()
        if (not prompt or prompt.isdigit() or prompt.startswith("/")
                or re.search(r"(?<![\w-])[\w-]{24,}(?![\w-])", prompt)
                or ai.PRIVATE.search(prompt) or ai.contains_credential(prompt)):
            raise HTTPException(422, "Use ordinary chat only. Remove private information.")
        if source == "web" and not action.request_id:
            raise HTTPException(422, "Missing request ID.")
        request = source + ":" + str(update if source == "telegram" else action.request_id)
        if request not in state["seen"]:
            if source == "web" and ai.claim_chat(db, key) > 6:
                raise HTTPException(429, "Retry next minute.")
            items = state["messages"]
            history = [dict(role=m["role"], content=m["content"]) for m in active()]
            sent = datetime.now(timezone.utc).isoformat()
            answer = ai.complete(history, prompt)
            for role, content, timestamp in [
                ("user", prompt, sent), ("assistant", answer, datetime.now(timezone.utc).isoformat())
            ]:
                items.append(dict(conversation=state["conversation"], role=role, source=source,
                                  sender="owner" if role == "user" else "assistant",
                                  timestamp=timestamp, content=content))
            del items[:-ai.HISTORY_MESSAGES]
            state["seen"].append(request)
            del state["seen"][:-200]
            dirty = True
    if dirty:
        nonce = secrets.token_bytes(12)
        encrypted = nonce + cipher.encrypt(nonce, json.dumps(state).encode(), aad)
        db.execute(text("DELETE FROM public.conversation_memory WHERE " + STORE), {"key": key})
        db.execute(text("""INSERT INTO public.conversation_memory
            (principal_id,workspace_id,intent_label,summary_ciphertext)
            VALUES (:key,'shared:v1','shared-v1',:blob)"""), dict(key=key, blob=encrypted))
    return dict(conversation=state["conversation"], messages=active(), threads=threads(), linked=linked, **extra)


@router.post("")
def web(action: Action, response: Response, request: Request, scope=Depends(_verified_scope)):
    response.headers["Cache-Control"] = "private, no-store"
    if not ai.enabled() or os.getenv("INSIGHTFLOW_SHARED_CHAT") != "1":
        raise HTTPException(404)
    try:
        with engine.begin() as db:
            claims = getattr(request.state, "verified_claims", None)
            if not isinstance(claims, dict) or not claims.get("sub") or claims.get("provider") != "supabase":
                raise HTTPException(403, "Access denied.")
            check_access(db, scope, claims["sub"])
            return thread(db, scope, action, "web", subject=claims["sub"])
    except HTTPException:
        raise
    except Exception:
        raise HTTPException(503, ai.UNAVAILABLE) from None


def pages(items):
    result = []
    page = ""
    for item in reversed(items):
        line = f"{item['timestamp'][:16]} UTC · {item['source']} · {item['sender']}\n{item['content']}\n"
        if len(line) + len(page) > 3440:
            result.append(page)
            page = ""
        page = line + page
    return result + [page or "No messages yet."]


def telegram(database, sender, raw, update):
    cmd, _, arg = raw.partition(" ")
    cmd = cmd.lower()
    if cmd in ("/help", "/start"):
        return None
    try:
        tag, _ = ai.identity(sender)
        with database.begin() as db:
            lock(db, tag)
            scope = db.execute(text("SELECT principal_id,workspace_id FROM private.chat_links "
                                    "WHERE binding=:tag"), {"tag": tag}).first()
            if cmd == "/link":
                if scope:
                    return "Already linked. Use /unlink first."
                proof = secrets.token_urlsafe(18)
                matched = db.execute(text("""UPDATE private.chat_links SET challenge=NULL,
                    candidate=:tag, proof=:proof WHERE challenge=:challenge AND binding IS NULL
                    AND NOT revoked AND subject_id IS NOT NULL AND expires>:now"""), dict(tag=tag, proof=digest(proof), challenge=digest(arg.strip()),
                                               now=int(time.time())))
                if matched.rowcount != 1:
                    return "Invalid or expired link. Start again in Shared chat."
                return ("Only enter this in your own signed-in InsightFlow Shared chat. "
                        "Never send it to another person.\n" + proof)
            if not scope:
                if cmd in ("/history", "/unlink", "/new", "/switch"):
                    return "Connect Telegram in InsightFlow Shared chat first."
                return None
            if cmd == "/status":
                thread(db, tuple(scope), Action(action="open"), "telegram", tag)
                ai.nvidia_nim.configuration()
                return "NVIDIA configured. Shared chat linked. Use /history to refresh."
            if cmd.startswith("/") and cmd not in ("/ask", "/reset", "/history", "/unlink", "/new", "/switch"):
                return None
            if cmd == "/switch" and not arg:
                info = thread(db, tuple(scope), Action(action="open"), "telegram", tag, update)
                return "Current first. Send /switch followed by the conversation ID.\n" + "\n".join(info["threads"])
            op = {"/switch": "switch", "/reset": "reset", "/new": "new", "/history": "open", "/unlink": "unlink"}.get(cmd, "send")
            prompt = arg if cmd == "/ask" else raw
            if op == "send":
                try:
                    ai.telegram_post("sendChatAction", {"chat_id": sender, "action": "typing"}, 1)
                except Exception:
                    pass
            result = thread(db, tuple(scope), Action(action=op, message=prompt, target=arg if op == "switch" else None), "telegram", tag, update)
            if op == "open":
                chunks = pages(result["messages"])
                page = int(arg) if re.fullmatch(r"[1-9][0-9]?", arg) else 1
                if page > len(chunks):
                    return "No such page."
                return f"Shared chat {page}/{len(chunks)} · /history N for older pages\n" + chunks[page-1]
            if op == "send":
                return result["messages"][-1]["content"]
            return {"unlink": "Telegram disconnected.", "new": "New shared conversation.",
                    "switch": "Conversation selected. Use /history."}.get(
                        op, "Shared context cleared. Expenses unchanged.")
    except HTTPException as error:
        return {403: "Access denied.", 409: "Chat busy. Retry shortly.",
                422: "Keep private information out of chat."}.get(error.status_code, ai.UNAVAILABLE)
    except Exception:
        return ai.UNAVAILABLE
