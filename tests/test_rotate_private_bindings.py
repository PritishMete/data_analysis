import secrets

import pytest

from firebase_authz.profile_crypto import ProfileCryptoError, protect_profile_value
from tools.rotate_private_bindings import PROFILE, read_field, rewrap


def test_rotation(monkeypatch):
    old, new = secrets.token_hex(32), secrets.token_hex(32)
    monkeypatch.setenv(PROFILE, old)
    row = dict(organization_id="org", principal_id="member", country_code="IN", id_proof_type="test")
    for field in ("phone", "id_proof"):
        for part, value in protect_profile_value("synthetic", field, "org", "member",
                                                 country_code="IN", id_proof_type="test").items():
            row[field + "_" + part] = value
    updated = rewrap(row, old, new)
    assert updated["id_proof_fingerprint"] != row["id_proof_fingerprint"]
    with pytest.raises(ProfileCryptoError):
        read_field(updated, "phone")
    with pytest.raises(ProfileCryptoError):
        rewrap(dict(row, principal_id="other"), old, new)
    monkeypatch.setenv(PROFILE, new)
    for field in ("phone", "id_proof"):
        assert read_field(updated, field) == "synthetic"
