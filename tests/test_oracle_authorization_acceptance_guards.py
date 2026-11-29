"""Static tests for the real authorization acceptance environment guard."""

import pytest

from tests.oracle_authorization_acceptance_guard import validate_disposable_postgres


def test_acceptance_guard_accepts_exact_local_test_database():
    url = "postgresql+psycopg://postgres@127.0.0.1:55433/insightflow_authz_test"

    validate_disposable_postgres(url, url)


@pytest.mark.parametrize(
    ("database_url", "configured_url", "reason"),
    [
        (
            "postgresql+psycopg://postgres@db.example.invalid/insightflow_authz_test",
            "postgresql+psycopg://postgres@db.example.invalid/insightflow_authz_test",
            "local",
        ),
        (
            "postgresql+psycopg://postgres@postgres/insightflow_authz_test",
            "postgresql+psycopg://postgres@postgres/insightflow_authz_test",
            "local",
        ),
        (
            "postgresql+psycopg://postgres@127.0.0.1:55433/other_database",
            "postgresql+psycopg://postgres@127.0.0.1:55433/other_database",
            "database name",
        ),
        (
            "sqlite:///insightflow_authz_test",
            "sqlite:///insightflow_authz_test",
            "PostgreSQL",
        ),
        (
            "postgresql+psycopg://postgres@127.0.0.1:55433/insightflow_authz_test",
            "postgresql+psycopg://postgres@127.0.0.1:5432/insightflow_authz_test",
            "same",
        ),
    ],
)
def test_acceptance_guard_rejects_unsafe_database_targets(
    database_url, configured_url, reason
):
    with pytest.raises(AssertionError, match=reason):
        validate_disposable_postgres(database_url, configured_url)
