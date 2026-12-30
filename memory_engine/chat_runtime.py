"""Restricted shared-chat SQL transport. Never accept a scope or an operation from JSON clients."""
import hashlib
import hmac
import json
import os
from functools import lru_cache

from fastapi import HTTPException
from sqlalchemy import create_engine, event, text


@lru_cache(maxsize=1)
def _restricted_engine():
    engine = create_engine(os.environ["INSIGHTFLOW_CHAT_DATABASE_URL"], hide_parameters=True,
                           echo=False, pool_pre_ping=True, execution_options={"chat_rpc": True})

    @event.listens_for(engine, "connect")
    def check_login(connection, _):
        # Reject accidental reuse of a privileged migration or application DSN.
        with connection.cursor() as cursor:
            cursor.execute("""
                SELECT current_user=session_user AND NOT (rolsuper OR rolbypassrls OR rolcreaterole)
                   AND NOT pg_catalog.has_schema_privilege(oid,'auth','USAGE')
                   AND NOT pg_catalog.has_table_privilege(oid,'private.chat_verifier','SELECT,INSERT,UPDATE,DELETE')
                   AND NOT pg_catalog.has_table_privilege(oid,'private.chat_links','SELECT,INSERT,UPDATE,DELETE')
                   AND NOT pg_catalog.has_table_privilege(oid,'public.conversation_memory','SELECT,INSERT,UPDATE,DELETE')
                   AND pg_catalog.has_function_privilege(oid,'private.chat_request(text,bytea)','EXECUTE')
                FROM pg_catalog.pg_roles WHERE rolname=current_user
            """)
            if cursor.fetchone() != (True,):
                raise HTTPException(503, "Invalid shared chat database privileges.")
        connection.rollback()

    return engine


def database(default):
    configured = [bool(os.environ.get(k)) for k in
                  ("INSIGHTFLOW_CHAT_DATABASE_URL", "INSIGHTFLOW_CHAT_SIGNING_KEY")]
    if any(configured):
        if not all(configured):
            raise HTTPException(503, "Incomplete shared chat configuration.")
        return _restricted_engine()
    return default


def restricted(conn):
    return conn.get_execution_options().get("chat_rpc", False)


def request(conn, op, **params):
    secret = bytes.fromhex(os.environ["INSIGHTFLOW_CHAT_SIGNING_KEY"])
    if len(secret) != 32:
        raise HTTPException(503)
    tx = conn.scalar(text("SELECT pg_catalog.pg_current_xact_id()::text"))
    body = json.dumps(dict(params, op=op, tx=tx))
    sig = hmac.digest(secret, body.encode(), hashlib.sha256)
    result = conn.scalar(text("SELECT private.chat_request(:body,:sig)"), {"body": body, "sig": sig})
    if result is None:
        raise HTTPException(403, "Access denied.")
    return result
