"""Use synthetic identities, isolated in-memory SQL and an in-process mailbox."""

import json
import re
import unittest
from pathlib import Path
from unittest.mock import patch
from uuid import uuid4

from sqlalchemy import create_engine, event

import personal_expenses as ledger


def local_db():
    engine = create_engine("sqlite://")
    ddl = (Path(__file__).parents[1] / "migrations/optional/personal_finance_v1.sql").read_text()
    with engine.begin() as db:
        db.exec_driver_sql("ATTACH DATABASE ':memory:' AS personal_finance")
        for table in re.findall(r"CREATE TABLE [^;]+;", ddl):
            db.exec_driver_sql(
                table.replace(" REFERENCES auth.users(id) ON DELETE CASCADE", "")
                .replace(" CHECK (extract(day from month) = 1)", "")
                .replace(" uuid ", " text ")
            )

    @event.listens_for(engine, "before_cursor_execute", retval=True)
    def sqlite_locks(conn, cursor, statement, parameters, context, executemany):
        return statement.replace(" FOR UPDATE", ""), parameters

    return engine


class ExpenseTest(unittest.TestCase):
    def setUp(self):
        self.owner, self.sid, self.other, self.alt = [str(uuid4()) for _ in range(4)]
        self.users = {
            "a": (self.owner, self.sid),
            "b": (self.other, self.alt),
            "a2": (self.owner, self.alt),
        }
        self.mail = []
        self.now = 1777777777
        db = local_db()
        self.addCleanup(db.dispose)
        mocks = [
            patch.object(ledger, "engine", db),
            patch.object(ledger, "_identity", side_effect=self.users.__getitem__),
            patch.object(ledger, "_account", return_value="fake@example.invalid"),
            patch.object(
                ledger, "send_email", side_effect=lambda to, subject, body: self.mail.append(body)
            ),
            patch.object(ledger, "time"),
        ]
        for mock in mocks:
            value = mock.start()
            self.addCleanup(mock.stop)
        value.time.side_effect = lambda: self.now

    def call(self, action, who="a", status=200, **data):
        response = ledger._dispatch(who, {"action": action, "month": "2026-12", **data})
        self.assertEqual(response.status_code, status)
        self.assertIn("no-store", response.headers["cache-control"])
        return json.loads(response.body)

    def request(self, who="a"):
        challenge = self.call("request", who)
        self.assertEqual(set(challenge), {"challenge", "digits"})
        self.assertEqual(challenge["digits"], 9)
        code = re.search(r"\b[0-9]{9}\b", self.mail[-1]).group()
        self.assertNotRegex(code, r"([0-9])\1")
        return {"challenge": challenge["challenge"], "code": code}

    def test_redraws_repeated_neighbors_and_keeps_leading_zero(self):
        with patch.object(
            ledger.secrets,
            "randbelow",
            side_effect=[
                0,
                112345678,
                123445678,
                123456788,
                18273645,
            ],
        ) as draw:
            challenge = self.request()
        self.assertEqual(draw.call_count, 5)
        draw.assert_called_with(1_000_000_000)
        self.assertEqual(challenge["code"], "018273645")
        self.call(
            "verify", status=403, code=challenge["code"][1:], challenge=challenge["challenge"]
        )
        self.call("verify", **challenge)

    def test_pre_release_challenge_can_be_used_only_once(self):
        with patch.object(ledger, "_expense_code", return_value="00226183"):
            nonce = self.call("request")["challenge"]
        self.call("verify", code="00226183", challenge=nonce)
        self.call("verify", status=403, code="00226183", challenge=nonce)

    def test_resend_replaces_previous_challenge_and_does_not_accept_partial_input(self):
        original = self.request()
        self.now += 61
        second = self.request()
        self.call("verify", status=403, **original)
        for invalid in ("", "1234567", "1234567890", "1234 5678", 123456789):
            self.call("verify", status=400, code=invalid, challenge=second["challenge"])
        self.call("verify", **second)

    def unlock(self, who="a"):
        challenge = self.request(who)
        access = self.call("verify", who, **challenge)
        self.call("verify", who, 403, **challenge)
        return access["grant"]

    def test_challenge_bound_to_session_expires_and_limits_guesses(self):
        challenge = self.request()
        self.call("request", status=429)
        self.call("verify", "a2", 403, **challenge)
        wrong = "0" * 9  # Adjacent duplicates are never issued.
        for _ in range(5):
            self.call("verify", status=403, code=wrong, challenge=challenge["challenge"])
        self.call("verify", status=403, **challenge)
        self.now += 61
        challenge = self.request()
        self.now += 300
        self.call("verify", status=403, **challenge)
        for _ in range(3):
            self.request()
            self.now += 61
        self.call("request", status=429)

    def test_revoke_and_expire(self):
        self.call("list", status=403)
        grant = self.unlock()
        self.call("list", "a2", 403, grant=grant)
        self.call("list", "b", 403, grant=grant)
        self.call("lock", grant=grant)
        self.call("list", status=403, grant=grant)
        self.now += 60
        grant = self.unlock()
        self.now += 300
        self.call("budget", status=403, grant=grant, paise=22)

    def test_active_grant_renewal_preserves_owner_binding_and_rejects_revival(self):
        grant = self.unlock()
        for _ in range(4):
            self.now += 180
            self.call("renew", "a2", 403, grant=grant)
            self.call("renew", "b", 403, grant=grant)
            self.call("renew", status=403, grant="x" * 43)
            self.assertEqual(self.call("renew", grant=grant), {"seconds": 300})
        self.call("list", grant=grant)
        self.assertEqual(len(self.mail), 1)
        self.call("lock", grant=grant)
        self.call("renew", status=403, grant=grant)
        grant = self.unlock()
        self.now += 300
        self.call("renew", status=403, grant=grant)
        self.call("list", status=403, grant=grant)

    def test_resend_and_sign_out_stop_renewal(self):
        grant = self.unlock()
        self.now += 90
        with patch.object(ledger, "_account", return_value=None):
            self.call("renew", status=401, grant=grant)
        self.request()
        self.call("renew", status=403, grant=grant)

    def test_private_month_operations_and_conflicts(self):
        a, b = self.unlock(), self.unlock("b")
        row = {
            "id": str(uuid4()),
            "date": "2026-12-01",
            "kind": "expense",
            "category": "Food",
            "description": "Tea",
            "paise": 1234,
        }
        self.call("budget", grant=a, paise=50000)
        sheet = self.call("add", grant=a, **row)
        self.assertEqual(sheet, {"entries": [dict(row, revision=1)], "budget": 50000})
        self.call("add", grant=a, status=409, **row)
        self.assertEqual(
            self.call("list", "b", grant=b, owner_id=self.owner), {"entries": [], "budget": 0}
        )
        self.assertFalse(self.call("list", month="2027-01", grant=a)["entries"])
        for action in ("edit", "remove"):
            self.call(action, "b", 409, grant=b, owner_id=self.owner, revision=1, **row)
        row.update(kind="income", paise=4321)
        edited = self.call("edit", grant=a, revision=1, **row)
        self.assertEqual(edited["entries"], [dict(row, revision=2)])
        self.call("remove", status=409, grant=a, revision=1, **row)
        self.assertFalse(self.call("remove", grant=a, revision=2, **row)["entries"])

    def test_input_and_signed_out(self):
        for amount in (False, 1.1, -1, "10", 100000000000):
            with self.assertRaises(ValueError):
                ledger._amount(amount)
        with patch.object(ledger, "_account", return_value=None):
            self.call("request", status=401)
            self.assertFalse(self.mail)
