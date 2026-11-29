"""No-network guard for the real authorization acceptance database."""

from urllib.parse import urlsplit


LOCAL_HOSTS = frozenset({"localhost", "127.0.0.1", "::1"})
TEST_DB_NAME = "insightflow_authz_test"
POSTGRES_SCHEMES = frozenset({"postgres", "postgresql", "postgresql+psycopg"})


def _target_signature(database_url: str) -> tuple[str, str, int, str]:
    parsed = urlsplit(database_url)
    if parsed.port is None:
        raise AssertionError("database URL must include an explicit non-default port")
    try:
        port = parsed.port
    except ValueError as exc:
        raise AssertionError("database URL has an invalid port") from exc
    return (
        parsed.scheme.lower(),
        (parsed.hostname or "").lower(),
        port,
        parsed.path.lstrip("/"),
    )


def validate_disposable_postgres(
    database_url: str, configured_database_url: str
) -> None:
    """Reject every database target except the exact disposable local database."""

    assert database_url.strip(), "AUTHZ_TEST_DATABASE_URL must be set"
    assert configured_database_url.strip(), "DATABASE_URL must be set explicitly"

    actual = _target_signature(database_url)
    configured = _target_signature(configured_database_url)

    assert actual[0] in POSTGRES_SCHEMES, "database target must use PostgreSQL"
    assert actual[1] in LOCAL_HOSTS, "database target must be local"
    assert actual[2] != 5432, "the default PostgreSQL port is not permitted"
    assert actual[3] == TEST_DB_NAME, f"database name must be {TEST_DB_NAME!r}"
    assert actual == configured, (
        "DATABASE_URL must be the same local disposable target as "
        "AUTHZ_TEST_DATABASE_URL"
    )
