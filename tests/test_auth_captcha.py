import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from firebase_authz import captcha


@pytest.fixture
def client(monkeypatch):
    monkeypatch.setenv("INSIGHTFLOW_TURNSTILE_SECRET_KEY", "unit-test-placeholder")
    monkeypatch.setenv("INSIGHTFLOW_TURNSTILE_ALLOWED_HOSTNAMES", "insightflow-3e8.pages.dev")
    app = FastAPI()
    app.include_router(captcha.router, prefix="/v1/authz")
    return TestClient(app)


def test_google_captcha_accepts_only_verified_matching_token(client, monkeypatch):
    def verify(secret, token):
        assert token == "fresh-token"
        return {"success": True, "hostname": "insightflow-3e8.pages.dev", "action": "google_sign_in"}
    monkeypatch.setattr(captcha, "_siteverify", verify)
    response = client.post("/v1/authz/captcha/google", json={"token": "fresh-token"})
    assert response.status_code == 204
    assert response.headers["cache-control"] == "no-store"
    assert not response.content


@pytest.mark.parametrize("result", [
    {"success": False, "error-codes": ["timeout-or-duplicate"]},
    {"success": True, "hostname": "other.example", "action": "google_sign_in"},
    {"success": True, "hostname": "insightflow-3e8.pages.dev", "action": "sign_up"},
    {"success": "true", "hostname": "insightflow-3e8.pages.dev", "action": "google_sign_in"},
    {"success": True, "action": "google_sign_in"},
])
def test_google_captcha_rejects_failed_replayed_or_mismatched_token(client, monkeypatch, result):
    monkeypatch.setattr(captcha, "_siteverify", lambda secret, token: result)
    response = client.post("/v1/authz/captcha/google", json={"token": "not-verified"})
    assert response.status_code == 403
    assert "not-verified" not in response.text


def test_google_captcha_fails_closed_without_provider_config(client, monkeypatch):
    monkeypatch.delenv("INSIGHTFLOW_TURNSTILE_SECRET_KEY")
    monkeypatch.setattr(captcha, "_siteverify", lambda *args: pytest.fail("must not call provider"))
    assert client.post("/v1/authz/captcha/google", json={"token": "token"}).status_code == 503


def test_google_captcha_provider_error_fails_closed(client, monkeypatch):
    def fail(*args):
        raise OSError("provider timeout")
    monkeypatch.setattr(captcha, "_siteverify", fail)
    response = client.post("/v1/authz/captcha/google", json={"token": "token"})
    assert response.status_code == 503
    assert "provider timeout" not in response.text


def test_invalid_token_does_not_call_provider(client, monkeypatch):
    monkeypatch.setattr(captcha, "_siteverify", lambda *args: pytest.fail("must not call provider"))
    for body in (
        {"token": ""},
        {"token": "sensitive-challenge-" * 200},
        {"token": {"secret": "unexpected-private-value"}},
        {"token": "short-token", "unexpected": "private-extra-field"},
    ):
        response = client.post("/v1/authz/captcha/google", json=body)
        assert response.status_code == 422
        assert response.json() == {"detail": "Invalid CAPTCHA request."}
        assert response.headers["cache-control"] == "no-store"


@pytest.mark.parametrize("prefix", ["1", "2", "3"])
def test_google_captcha_refuses_provider_dummy_secret(client, monkeypatch, prefix):
    monkeypatch.setenv("INSIGHTFLOW_TURNSTILE_SECRET_KEY", prefix + "x" + "0" * 31 + "AA")
    monkeypatch.setattr(captcha, "_siteverify", lambda *args: pytest.fail("must not call provider"))
    response = client.post("/v1/authz/captcha/google", json={"token": "token"})
    assert response.status_code == 503


def test_google_hcaptcha_fallback_binds_sitekey_and_hostname(client, monkeypatch):
    monkeypatch.setenv("INSIGHTFLOW_HCAPTCHA_SECRET_KEY", "private-test-placeholder")
    monkeypatch.setenv("INSIGHTFLOW_HCAPTCHA_SITE_KEY", "dedicated-google-sitekey")
    outcome = {"success": True, "hostname": "insightflow-3e8.pages.dev"}

    def verify(secret, token, *, hcaptcha_sitekey):
        assert (secret, token, hcaptcha_sitekey) == (
            "private-test-placeholder", "fresh", "dedicated-google-sitekey"
        )
        return outcome

    monkeypatch.setattr(captcha, "_siteverify", verify)
    body = {"token": "hcaptcha:fresh"}
    assert client.post("/v1/authz/captcha/google", json=body).status_code == 204
    outcome["hostname"] = "another.example"
    assert client.post("/v1/authz/captcha/google", json=body).status_code == 403
