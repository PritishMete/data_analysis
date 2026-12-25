"""Encrypted, short-lived query filters. No rows, chat transcripts or model replies."""

import base64
import json
import logging
import os
import re
import time

from cryptography.fernet import Fernet, InvalidToken
from sqlalchemy import text

# Only constants selected by these patterns may cross the provider boundary.
_CUES = {
    "FOLLOW_UP": r"^(?:and |what about|how about|what if|now |instead|same |only |also |exclude |without |include |those |show (?:me )?(?:those|them)|undo |go back)",
    "OUTFLOW": r"\b(?:spent|spending|paid|debits?|deducted|expenses?|debited|outgoing)\b",
    "INFLOW": r"\b(?:received|credits?|credited|incoming|deposits?)\b",
    "REMOVE": r"\b(?:without|remove|exclude|excluding|leave out|skip|ignore)\b",
    "KEEP_ONLY": r"\bonly\b",
    "UPPER_BOUND": r"\b(?:up to|under|below|at most|upto)\b",
    "UNMATCHED": r"\b(?:pending|unmatched|unreimbursed|not added|not repaid|not returned)\b",
    "COUNT": r"\bhow many\b",
    "SUM": r"\b(?:total|sum|how much)\b",
    "MEAN": r"\b(?:mean|average|avg)\b",
    "MAX": r"\b(?:largest|highest|biggest|maximum)\b",
    "MIN": r"\b(?:lowest|smallest|minimum)\b",
    "PEAK": r"\b(?:peak|most expensive|costliest|priciest)\b",
    "TYPICAL": r"\b(?:on average|per transaction|typical)\b",
    "CHEAP": r"\b(?:cheapest|least expensive)\b",
    "LIST": r"\b(?:list|show|which|check)\b",
}
_PROMPT = (
    "Choose the requested result from anonymized intent signals. "
    "Reply with one word only: LIST, SUM, COUNT, MAX, MIN, MEAN. "
    "Choose LIST unless another operation is explicitly requested."
)


def signals(raw):
    return [
        label for label, pattern in _CUES.items() if re.search(pattern, raw.lower())
    ]


def follow(raw):
    q = raw.lower().strip(" .?!")
    if q in {"forget context", "clear context", "undo filter", "go back", "/forget"}:
        return True
    cues = signals(q)
    return (
        "FOLLOW_UP" in cues
        and bool(
            re.search(
                r"\b(?:those|them|same|that|instead|without|exclude|excluding|skip|only|under|below|about|total|pending|highest|lowest|average|debits?|credits?|remove|ignore|leave out)\b",
                q,
            )
        )
        or bool(
            {"INFLOW", "OUTFLOW"} & set(cues)
            and re.match(r"^(?:what|which|how|list|show|find|give|tell|check)\b", q)
        )
    )


def operation(raw):
    import httpx

    from common.nvidia_nim import BASE_URL, DEFAULT_MODEL

    cues = signals(raw)
    options = [k for k in ("MEAN", "MAX", "MIN", "COUNT", "SUM") if k in cues]
    for cue, op in (("PEAK", "MAX"), ("TYPICAL", "MEAN"), ("CHEAP", "MIN")):
        if cue in cues:
            options.insert(0, op)
    fallback = options[0] if options else "LIST"
    key = os.getenv("NVIDIA_API_KEY")
    if not key or os.getenv("NVIDIA_BASE_URL", BASE_URL).rstrip("/") != BASE_URL:
        return fallback
    try:
        response = httpx.post(
            BASE_URL + "/chat/completions",
            timeout=4,
            follow_redirects=False,
            headers={"Authorization": "Bearer " + key},
            json={
                "model": os.getenv("NVIDIA_MODEL") or DEFAULT_MODEL,
                "messages": [
                    {"role": "system", "content": _PROMPT},
                    {"role": "user", "content": " ".join(cues)},
                ],
                "temperature": 0,
                "max_tokens": 12,
                "chat_template_kwargs": {"enable_thinking": False},
            },
        )
        response.raise_for_status()
        result = response.json()["choices"][0]["message"]["content"].strip().upper()
        if result in (options or ["LIST"]):
            logging.getLogger().info("Private ledger intent accepted")
            return result
    except (
        httpx.HTTPError,
        KeyError,
        TypeError,
        IndexError,
        AttributeError,
        ValueError,
    ):
        pass
    logging.getLogger().warning("Private ledger intent fallback")
    return fallback


def _cipher(row):
    from telegram_expenses import _mac

    return Fernet(
        base64.urlsafe_b64encode(
            _mac("context-v1", str(row.owner_id), row.binding, row.sent_at)
        )
    )


def read(row):
    if not row.query_context or row.grant_expires <= time.time():
        return []
    try:
        return json.loads(_cipher(row).decrypt(row.query_context.encode(), ttl=1800))
    except (InvalidToken, ValueError):
        return []


def write(db, row, history):
    token = (
        _cipher(row).encrypt(json.dumps(history[-5:]).encode()).decode()
        if history
        else None
    )
    db.execute(
        text("""UPDATE personal_finance.telegram_access SET query_context=:token
        WHERE singleton AND owner_id=:owner AND binding=:binding AND sent_at=:sent"""),
        {
            "token": token,
            "owner": row.owner_id,
            "binding": row.binding,
            "sent": row.sent_at,
        },
    )
