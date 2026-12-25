import pytest


class _FakeResult:
    def __init__(self, mapping=None, scalar=None):
        self._mapping = mapping
        self._scalar = scalar

    def mappings(self):
        return self

    def first(self):
        return self._mapping

    def scalar_one_or_none(self):
        return self._scalar

    def scalars(self):
        return self

    def all(self):
        return [] if self._scalar is None else [self._scalar]


class _FakeDb:
    def __init__(self, actor, *, fail_insert=False):
        self.actor = actor
        self.fail_insert = fail_insert
        self.inserts = []

    def execute(self, statement, params=None):
        sql = str(statement)
        if "SELECT b.principal_id" in sql:
            return _FakeResult(mapping=self.actor)
        if "role_permissions" in sql:
            return _FakeResult(scalar=1)
        if "SELECT name FROM organizations" in sql:
            return _FakeResult(scalar="Example Organization")
        if "FROM locations" in sql:
            return _FakeResult(mapping={"location_id": "loc_main", "status": "active"})
        if "FROM member_roles" in sql:
            return _FakeResult(scalar="organization_owner")
        if "INSERT INTO invitations" in sql:
            if self.fail_insert:
                raise RuntimeError("database insert failed")
            self.inserts.append(dict(params or {}))
            return _FakeResult()
        return _FakeResult()


class _FakeContext:
    def __init__(self, db):
        self.db = db

    def __enter__(self):
        return self.db

    def __exit__(self, exc_type, exc, tb):
        return False


def _patch_invitation_db(monkeypatch, db):
    import firebase_authz.supabase_provider as provider

    monkeypatch.setattr(provider, "SessionLocal", lambda: _FakeContext(db))

    class _Begin:
        def __enter__(self):
            return db

        def __exit__(self, exc_type, exc, tb):
            return False

    monkeypatch.setattr(provider.SessionLocal, "begin", lambda: _Begin(), raising=False)


def _claims():
    return {
        "uid": "actor-user",
        "sub": "actor-user",
        "email": "actor@example.com",
        "firebase": {
            "sign_in_provider": "password",
            "identities": {"password": ["actor-user"]},
        },
    }


def _actor():
    return {"principal_id": "prn_actor", "employee_id": "EMP001", "status": "active"}


def test_new_email_creates_invitation_with_new_auth_user(monkeypatch):
    import firebase_authz.supabase_provider as provider

    db = _FakeDb(_actor())
    _patch_invitation_db(monkeypatch, db)
    monkeypatch.setattr(
        provider,
        "invite_user_by_email",
        lambda email, redirect_to, *, organization_name: {
            "user_id": "auth-new-user",
            "email_confirmed": False,
        },
    )
    monkeypatch.setattr(
        provider,
        "find_user_by_email",
        lambda email: pytest.fail("existing-user lookup must not run for a new Auth user"),
    )

    result = provider.create_invitation(
        _claims(), "org_test", "new@example.com", "data_analyst", location_id="loc_main"
    )

    assert result["status"] == "invited"
    assert result["email_delivery_status"] == "initiated"
    assert result["password_setup_required"] is True
    assert db.inserts[0]["auth_user"] == "auth-new-user"


@pytest.mark.parametrize("opted_out", [False, True])
def test_existing_account_invitation_respects_notification_opt_out(monkeypatch, opted_out):
    import firebase_authz.supabase_provider as provider

    unsubscribe_link = "https://api.example.test/v1/authz/email/unsubscribe?token=example"
    sent = []
    monkeypatch.setenv("ORACLE_EMAIL_DELIVERY_ENABLED", "true")
    monkeypatch.setattr(
        provider, "notification_unsubscribe_url",
        lambda user_id: None if opted_out else unsubscribe_link,
    )
    monkeypatch.setattr(provider, "send_email", lambda to, subject, body, *, unsubscribe_url: sent.append((to, body, unsubscribe_url)))
    db = _FakeDb(_actor())
    _patch_invitation_db(monkeypatch, db)

    class DuplicateError(Exception):
        status_code = 422

        def __str__(self):
            return "A user with this email address has already been registered"

    calls = {"invite": 0}

    def duplicate_invite(email, redirect_to, *, organization_name):
        calls["invite"] += 1
        raise DuplicateError()

    monkeypatch.setattr(provider, "invite_user_by_email", duplicate_invite)
    monkeypatch.setattr(
        provider,
        "find_user_by_email",
        lambda email: {
            "user_id": "auth-existing-user",
            "email_confirmed": True,
        },
    )

    result = provider.create_invitation(
        _claims(), "org_test", "existing@example.com", "data_analyst", location_id="loc_main"
    )

    assert calls["invite"] == 1
    assert result["email_delivery_status"] == "existing_account"
    assert result["password_setup_required"] is False
    assert db.inserts[0]["auth_user"] == "auth-existing-user"
    if opted_out:
        assert sent == []
    else:
        assert len(sent) == 1
        assert sent[0][0] == "existing@example.com"
        assert unsubscribe_link not in sent[0][1]
        assert sent[0][2] == unsubscribe_link


def test_existing_unconfirmed_auth_user_is_rejected_without_local_invitation(monkeypatch):
    import firebase_authz.supabase_provider as provider
    from firebase_authz.service import AuthzError

    db = _FakeDb(_actor())
    _patch_invitation_db(monkeypatch, db)

    class DuplicateError(Exception):
        status_code = 422

        def __str__(self):
            return "A user with this email address has already been registered"

    monkeypatch.setattr(
        provider,
        "invite_user_by_email",
        lambda *_, **__: (_ for _ in ()).throw(DuplicateError()),
    )
    monkeypatch.setattr(
        provider,
        "find_user_by_email",
        lambda email: {"user_id": "auth-unconfirmed", "email_confirmed": False},
    )

    with pytest.raises(AuthzError, match="unconfirmed Auth account"):
        provider.create_invitation(
            _claims(), "org_test", "unconfirmed@example.com", "data_analyst", location_id="loc_main"
        )

    assert db.inserts == []


def test_database_insertion_failure_does_not_return_success(monkeypatch):
    import firebase_authz.supabase_provider as provider

    db = _FakeDb(_actor(), fail_insert=True)
    _patch_invitation_db(monkeypatch, db)
    monkeypatch.setattr(
        provider,
        "invite_user_by_email",
        lambda email, redirect_to, *, organization_name: {"user_id": "auth-new-user", "email_confirmed": False},
    )

    with pytest.raises(RuntimeError, match="database insert failed"):
        provider.create_invitation(
            _claims(), "org_test", "db-failure@example.com", "data_analyst", location_id="loc_main"
        )


@pytest.mark.parametrize("confirmed", [True, False])
def test_invitation_resend_preserves_recipient_and_checks_identity(monkeypatch, confirmed):
    from firebase_authz import supabase_provider as provider
    row = {"email": "member@example.test", "auth_user_id": "member", "name": "Example"}
    account = {"user_id": "different", "email_confirmed": confirmed}
    sent = []
    monkeypatch.setenv("INSIGHTFLOW_MAIL_ENABLED", "true")
    monkeypatch.setenv("INSIGHTFLOW_EMPLOYEE_INVITE_REDIRECT", "https://example.test/employee-invite")
    monkeypatch.setattr(provider, "find_user_by_email", lambda email: account)
    monkeypatch.setattr(provider, "notification_unsubscribe_url", lambda uid: "https://example.test/unsubscribe")
    monkeypatch.setattr(provider, "invite_user_by_email", lambda email, *a, **kw: sent.append(("invite", email)))
    monkeypatch.setattr(provider, "send_email", lambda email, *a, **kw: sent.append(("reminder", email)))
    with pytest.raises(provider.AuthzError):
        provider._resend_invitation(row)
    account["user_id"] = "member"
    provider._resend_invitation(row)
    assert sent == [("reminder" if confirmed else "invite", row["email"])]
