import re

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient
from sqlalchemy import create_engine, text
from sqlalchemy.orm import sessionmaker
from sqlalchemy.pool import StaticPool

from firebase_authz import email_unsubscribe
from security_hardening import OriginProtectionMiddleware


RECIPIENT = "9c37b589-455c-4aaf-aa0d-198a20dcaa39"
OTHER_RECIPIENT = "1bef8193-45ae-442f-8bc2-da7daefac154"


@pytest.fixture
def client(monkeypatch):
    monkeypatch.setenv("INSIGHTFLOW_EMAIL_UNSUBSCRIBE_SECRET", "test-only-key:" + "a" * 64)
    monkeypatch.setenv("INSIGHTFLOW_EMAIL_UNSUBSCRIBE_ORIGIN", "https://api.example.test")
    engine = create_engine(
        "sqlite://", poolclass=StaticPool, connect_args={"check_same_thread": False}
    )
    with engine.begin() as connection:
        connection.execute(text("""
            CREATE TABLE email_notification_opt_outs (
                recipient_digest VARCHAR(64) PRIMARY KEY,
                unsubscribed_at TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP
            )
        """))
    monkeypatch.setattr(email_unsubscribe, "SessionLocal", sessionmaker(bind=engine))
    app = FastAPI()
    app.add_middleware(OriginProtectionMiddleware)
    app.include_router(email_unsubscribe.router, prefix="/v1/authz")
    with TestClient(app) as browser:
        yield browser
    engine.dispose()


def test_get_only_displays_confirmation_and_post_stops_future_notifications(client):
    url = email_unsubscribe.notification_unsubscribe_url(RECIPIENT)
    assert url.startswith("https://api.example.test/v1/authz/email/unsubscribe?")
    assert RECIPIENT not in url
    page = client.get(url)
    assert page.status_code == 200
    assert page.headers["cache-control"] == "no-store"
    assert page.headers["referrer-policy"] == "no-referrer"
    assert 'method="post"' in page.text
    assert email_unsubscribe.notification_unsubscribe_url(RECIPIENT) == url

    token = re.search(r'name="token" value="([a-f0-9.]+)"', page.text).group(1)
    for origin in ("null", "https://api.example.test"):
        response = client.post(
            "/v1/authz/email/unsubscribe", data={"token": token}, headers={"Origin": origin}
        )
        assert response.status_code == 200
        assert "unsubscribed" in response.text.lower()

    assert email_unsubscribe.notification_unsubscribe_url(RECIPIENT) is None
    assert email_unsubscribe.notification_unsubscribe_url(OTHER_RECIPIENT) is not None


def test_recipient_cannot_be_swapped_in_an_unsubscribe_link(client):
    legitimate = email_unsubscribe.notification_unsubscribe_url(RECIPIENT).split("token=")[1]
    other = email_unsubscribe.notification_unsubscribe_url(OTHER_RECIPIENT).split("token=")[1]
    forged = other.split(".")[0] + "." + legitimate.split(".")[1]
    response = client.post("/v1/authz/email/unsubscribe", data={"token": forged})
    assert response.status_code == 400
    assert forged not in response.text
    assert email_unsubscribe.notification_unsubscribe_url(OTHER_RECIPIENT) is not None


def test_notifications_fail_closed_when_unsubscribe_is_not_configured(client, monkeypatch):
    monkeypatch.delenv("INSIGHTFLOW_EMAIL_UNSUBSCRIBE_SECRET")
    with pytest.raises(email_unsubscribe.UnsubscribeConfigurationError):
        email_unsubscribe.notification_unsubscribe_url(RECIPIENT)
    assert client.get("/v1/authz/email/unsubscribe", params={"token": "invalid"}).status_code == 400

def test_other_origins_cannot_submit_an_unsubscribe_confirmation(client):
    token = email_unsubscribe.notification_unsubscribe_url(RECIPIENT).split("token=")[1]
    response = client.post(
        "/v1/authz/email/unsubscribe",
        data={"token": token},
        headers={"Origin": "https://unrelated.example.test"},
    )
    assert response.status_code == 403
    assert email_unsubscribe.notification_unsubscribe_url(RECIPIENT) is not None


def test_one_click_requires_signed_url_and_explicit_post(client):
    url = email_unsubscribe.notification_unsubscribe_url(RECIPIENT)
    assert client.post(url).status_code == 400
    data = {"List-Unsubscribe": "One-Click"}
    assert client.post(url + "x", data=data).status_code == 400
    assert email_unsubscribe.notification_unsubscribe_url(RECIPIENT) == url
    assert client.post(url, data=data).status_code == 200
    assert client.post(url, files={"List-Unsubscribe": (None, "One-Click")}).status_code == 200
    assert email_unsubscribe.notification_unsubscribe_url(RECIPIENT) is None
    assert email_unsubscribe.notification_unsubscribe_url(OTHER_RECIPIENT)
