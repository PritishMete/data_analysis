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
        {"token": "x" * 2049},
        {"token": "hcaptcha:"},
        {"token": "hcaptcha:   "},
        {"token": "hcaptcha:" + "x" * 16385},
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


@pytest.mark.parametrize("size", [2049, 16384])
def test_long_hcaptcha_requires_successful_provider_verification(client, monkeypatch, size):
    monkeypatch.setenv("INSIGHTFLOW_HCAPTCHA_SECRET_KEY", "private-test-placeholder")
    monkeypatch.setenv("INSIGHTFLOW_HCAPTCHA_SITE_KEY", "dedicated-google-sitekey")
    proof = "a" * size
    calls = []

    def verify(secret, token, *, hcaptcha_sitekey):
        assert token == proof
        assert hcaptcha_sitekey == "dedicated-google-sitekey"
        calls.append(len(token))
        return {"success": len(calls) == 1, "hostname": "insightflow-3e8.pages.dev"}

    monkeypatch.setattr(captcha, "_siteverify", verify)
    body = {"token": "hcaptcha:" + proof}
    assert client.post("/v1/authz/captcha/google", json=body).status_code == 204
    rejected = client.post("/v1/authz/captcha/google", json=body)
    assert rejected.status_code == 403
    assert proof not in rejected.text
    assert calls == [size, size]


@pytest.mark.parametrize(("result", "reason"), [
    ({"success": False, "error-codes": ["private-value", "sitekey-secret-mismatch"]}, "sitekey-secret-mismatch"),
    ({"success": False, "error-codes": ["private-value"]}, "provider-rejected"),
    ({"success": False, "error-codes": [{}]}, "provider-rejected"),
    ({"success": True}, "hostname-missing"),
    ({"success": True, "hostname": "not-provided"}, "hostname-not-provided"),
    ({"success": True, "hostname": "private-value"}, "hostname-mismatch"),
])
def test_google_rejection_logs_only_safe_reason(client, monkeypatch, caplog, result, reason):
    monkeypatch.setenv("INSIGHTFLOW_HCAPTCHA_SECRET_KEY", "private-value")
    monkeypatch.setenv("INSIGHTFLOW_HCAPTCHA_SITE_KEY", "dedicated-google-sitekey")
    monkeypatch.setattr(captcha, "_siteverify", lambda *args, **kwargs: result)
    response = client.post("/v1/authz/captcha/google", json={"token": "hcaptcha:private-proof"})
    assert response.status_code == 403
    assert response.json() == {"detail": "CAPTCHA verification failed."}
    assert f"google_captcha_rejected provider=hcaptcha reason={reason}" in caplog.messages
    assert "private-value" not in caplog.text
    assert "private-proof" not in caplog.text


def test_google_browser_hcaptcha_checks_sitekey_and_exact_origin(client, monkeypatch):
    monkeypatch.setenv("INSIGHTFLOW_HCAPTCHA_SECRET_KEY", "private-test-placeholder")
    monkeypatch.setenv("INSIGHTFLOW_HCAPTCHA_SITE_KEY", "dedicated-google-sitekey")
    result = {"success": True, "hostname": "different.example"}

    def verify(secret, token, *, hcaptcha_sitekey):
        assert hcaptcha_sitekey == "dedicated-google-sitekey"
        assert token == "fresh"
        return result

    monkeypatch.setattr(captcha, "_siteverify", verify)
    body = {"token": "hcaptcha:fresh"}
    headers = {"Origin": "https://insightflow-3e8.pages.dev"}
    response = client.post("/v1/authz/captcha/google", json=body, headers=headers)
    assert response.status_code == 204
    assert response.headers["cache-control"] == "no-store"
    for error in ("already-seen-response", "invalid-input-response", "sitekey-secret-mismatch"):
        result.update(success=False, **{"error-codes": [error]})
        assert client.post("/v1/authz/captcha/google", json=body, headers=headers).status_code == 403


@pytest.mark.parametrize("origin", [
    "null", "http://insightflow-3e8.pages.dev", "https://insightflow-3e8.pages.dev.other.example",
    "https://other.example", "https://insightflow-3e8.pages.dev:8443", "",
])
def test_google_rejects_wrong_browser_origin_even_with_matching_hostname(client, monkeypatch, origin):
    monkeypatch.setenv("INSIGHTFLOW_HCAPTCHA_SECRET_KEY", "private-test-placeholder")
    monkeypatch.setenv("INSIGHTFLOW_HCAPTCHA_SITE_KEY", "dedicated-google-sitekey")
    monkeypatch.setattr(captcha, "_siteverify", lambda *args, **kwargs: {
        "success": True, "hostname": "insightflow-3e8.pages.dev",
    })
    response = client.post("/v1/authz/captcha/google", json={"token": "hcaptcha:fresh"},
                           headers={"Origin": origin})
    assert response.status_code == 403


def test_google_origin_does_not_override_turnstile_action_or_host(client, monkeypatch):
    monkeypatch.setattr(captcha, "_siteverify", lambda *args: {
        "success": True, "action": "google_sign_in", "hostname": "different.example",
    })
    response = client.post("/v1/authz/captcha/google", json={"token": "proof"},
                           headers={"Origin": "https://insightflow-3e8.pages.dev"})
    assert response.status_code == 403
