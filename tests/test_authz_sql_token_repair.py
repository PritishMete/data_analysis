import os
from pathlib import Path

import pytest
from sqlalchemy import create_engine, text


ROOT = Path(__file__).resolve().parents[1]
DATABASE_URL = os.environ.get("AUTHZ_TEST_DATABASE_URL", "")


@pytest.mark.skipif(
    not DATABASE_URL.startswith(("postgresql://", "postgresql+psycopg://")),
    reason="Requires the disposable PostgreSQL AUTHZ_TEST_DATABASE_URL.",
)
def test_nullable_authorization_bindings_execute_as_typed_postgres_parameters():
    engine = create_engine(DATABASE_URL, future=True)
    with engine.connect() as conn:
        row = conn.execute(
            text(
                """
                SELECT
                  (CAST(:role_id AS TEXT) IS NULL OR 'manager'=CAST(:role_id AS TEXT)) AS role_ok,
                  (CAST(:branch AS TEXT) IS NULL OR 'branch'=CAST(:branch AS TEXT)) AS branch_ok,
                  (CAST(:exclude_proposal AS TEXT) IS NULL OR 'proposal'<>CAST(:exclude_proposal AS TEXT)) AS proposal_ok
                """
            ),
            {"role_id": None, "branch": None, "exclude_proposal": None},
        ).mappings().one()
    assert row == {"role_ok": True, "branch_ok": True, "proposal_ok": True}


def test_authorization_sql_does_not_leave_nullable_parameters_untyped():
    sources = [
        ROOT / "firebase_authz" / "supabase_provider.py",
        ROOT / "firebase_authz" / "admin_diagnostics.py",
        ROOT / "dataset_storage" / "proposals.py",
    ]
    for source in sources:
        text_value = source.read_text(encoding="utf-8")
        assert ":role_id IS NULL" not in text_value
        assert ":branch IS NULL" not in text_value
        assert ":exclude_proposal IS NULL" not in text_value

