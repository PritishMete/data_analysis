"""Offline migration. Call migrate inside a transaction in an isolated process.

Hold the transaction through the Lambda/webhook cutover. Roll back on
verification failure and restore the prior service configuration. Never
log SQL parameters or keys. Rehearse with rollback before the real cutover.
"""
import hmac
import os
from unittest.mock import patch

from sqlalchemy import text

from firebase_authz.profile_crypto import protect_profile_value, reveal_profile_value
from telegram_expenses import binding

PROFILE = "INSIGHTFLOW_PROFILE_PII_KEY"
WEBHOOK = "TELEGRAM_WEBHOOK_SECRET"


def read_field(row, field):
    return reveal_profile_value(
        row[field + "_ciphertext"], row[field + "_salt"], row[field + "_hmac"],
        field, row["organization_id"], row["principal_id"],
    )


def rewrap(row, old, new):
    if old == new:
        raise ValueError("Expected a fresh profile key")
    result = dict(row)
    for field in ("phone", "id_proof"):
        with patch.dict(os.environ, {PROFILE: old}):
            value = read_field(row, field)
        if value is None:
            if any(row[field + "_" + k] is not None for k in ("ciphertext", "salt", "hmac")):
                raise ValueError("Incomplete profile field")
            continue
        with patch.dict(os.environ, {PROFILE: new}):
            data = protect_profile_value(
                value, field, row["organization_id"], row["principal_id"],
                country_code=row["country_code"], id_proof_type=row["id_proof_type"],
            )
            for part in ("ciphertext", "salt", "hmac"):
                result[field + "_" + part] = data[part]
            if field == "id_proof":
                result["id_proof_fingerprint"] = data["fingerprint"]
            if read_field(result, field) != value:
                raise ValueError("Profile verification failed")
    return result


def migrate(conn, old, new):
    if not conn.in_transaction() or old[WEBHOOK] == new[WEBHOOK]:
        raise ValueError("Transaction and replacement keys required")
    conn.execute(text("SET LOCAL lock_timeout = '5s'"))
    conn.execute(text("SELECT pg_advisory_xact_lock(hashtext('insightflow-authz-migrations'))"))
    conn.execute(text("LOCK TABLE public.organization_member_profiles, personal_finance.telegram_access IN EXCLUSIVE MODE"))
    pair = conn.execute(text("""
        SELECT a.owner_id, a.binding, a.draft IS NOT NULL AS pending, u.email
        FROM personal_finance.telegram_access a JOIN auth.users u ON u.id=a.owner_id
        WHERE a.singleton AND u.email_confirmed_at IS NOT NULL AND u.deleted_at IS NULL
          AND NOT u.is_anonymous AND (u.banned_until IS NULL OR u.banned_until <= now())
    """)).one()
    with patch.dict(os.environ, {"TELEGRAM_OWNER_ID": old["TELEGRAM_OWNER_ID"], WEBHOOK: old[WEBHOOK]}):
        if pair.pending or not hmac.compare_digest(pair.binding, binding(pair.owner_id, pair.email)):
            raise ValueError("Pending draft or mismatched pairing")
        os.environ[WEBHOOK] = new[WEBHOOK]
        fresh = binding(pair.owner_id, pair.email)
    rows = conn.execute(text("""
        SELECT organization_id, principal_id, country_code, id_proof_type,
               phone_ciphertext, phone_salt, phone_hmac, id_proof_ciphertext,
               id_proof_salt, id_proof_hmac, id_proof_fingerprint
        FROM public.organization_member_profiles
    """)).mappings().all()
    for row in rows:
        data = rewrap(row, old[PROFILE], new[PROFILE])
        changed = conn.execute(text("""
            UPDATE public.organization_member_profiles
            SET phone_ciphertext=:phone_ciphertext, phone_salt=:phone_salt,
                phone_hmac=:phone_hmac, id_proof_ciphertext=:id_proof_ciphertext,
                id_proof_salt=:id_proof_salt, id_proof_hmac=:id_proof_hmac,
                id_proof_fingerprint=:id_proof_fingerprint
            WHERE organization_id=:organization_id AND principal_id=:principal_id
        """), data)
        if changed.rowcount != 1:
            raise ValueError("Unexpected profile count")
    changed = conn.execute(text("""
        UPDATE personal_finance.telegram_access SET binding=:fresh, code_hash=NULL,
            grant_expires=0, query_context=NULL, active_ledger=NULL
        WHERE singleton AND owner_id=:owner AND binding=:previous AND draft IS NULL
    """), {"fresh": fresh, "owner": pair.owner_id, "previous": pair.binding})
    if changed.rowcount != 1:
        raise ValueError("Pairing changed")
    return len(rows)
