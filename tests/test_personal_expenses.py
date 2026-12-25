"""Use synthetic identities, isolated in-memory SQL and an in-process mailbox."""

import json
import os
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
    ddl += (Path(__file__).parents[1] / "migrations/optional/expense_topics_v1.sql").read_text()
    with engine.begin() as db:
        db.exec_driver_sql("ATTACH DATABASE ':memory:' AS personal_finance")
        for table in re.findall(r"CREATE TABLE [^;]+;", ddl):
            db.exec_driver_sql(
                table.replace(" REFERENCES auth.users(id) ON DELETE CASCADE", "")
                .replace(" CHECK (extract(day from month) = 1)", "")
                .replace(" uuid ", " text ")
            )

        db.exec_driver_sql("ALTER TABLE personal_finance.entries ADD COLUMN ledger text")

    @event.listens_for(engine, "before_cursor_execute", retval=True)
    def sqlite_locks(conn, cursor, statement, parameters, context, executemany):
        return statement.replace(" FOR UPDATE OF a", "").replace(" FOR UPDATE", ""), parameters

    return engine


class ExpenseTest(unittest.TestCase):
    def setUp(self):
        env = patch.dict(os.environ, INSIGHTFLOW_EXPENSE_TEST="")
        env.start()
        self.addCleanup(env.stop)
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

    def request(self, who="a", **capabilities):
        challenge = self.call("request", who, **capabilities)
        self.assertEqual(set(challenge), {"challenge", "digits"})
        code = re.search(r"Enter ([0-9]+) in InsightFlow", self.mail[-1]).group(1)
        self.assertEqual(challenge["digits"], len(code))
        self.assertIn(f"{len(code)}-digit", self.mail[-1])
        self.assertNotRegex(code, r"([0-9])\1")
        return {"challenge": challenge["challenge"], "code": code}

    def test_old_tabs_and_unrecognized_capabilities_always_receive_eight_digits(self):
        for flags in ({}, {"variable_digits": "true"}, {"digits": 1}, {"variable_digits": False}):
            challenge = self.request(**flags)
            self.assertEqual(len(challenge["code"]), 8)
            self.call("verify", **challenge)
            self.now += 61

    def test_random_length_matches_email_and_rejects_truncation_and_replay(self):
        for length in (6, 8, 10):
            with patch.object(ledger.secrets, "choice", return_value=length) as choose:
                challenge = self.request(variable_digits=True, digits=1)
            choose.assert_called_once_with((6, 8, 10))
            self.assertEqual(len(challenge["code"]), length)
            if length == 10:
                self.call("verify", status=403, **{**challenge, "code": challenge["code"][:8]})
            self.call("verify", **challenge)
            self.call("verify", status=403, **challenge)
            self.now += 61

    def test_resend_changes_length_and_invalidates_previous_code(self):
        with patch.object(ledger.secrets, "choice", side_effect=[6, 10]):
            old = self.request(variable_digits=True)
            self.now += 61
            new = self.request(variable_digits=True)
        self.assertEqual((len(old["code"]), len(new["code"])), (6, 10))
        self.call("verify", status=403, **old)
        self.call("verify", **new)

    def test_redraws_repeated_neighbors_and_keeps_leading_zero(self):
        with (
            patch.object(
                ledger.secrets,
                "randbelow",
                side_effect=[
                    0,
                    112345678,
                    123445678,
                    1234567880,
                    182736459,
                ],
            ) as draw,
            patch.object(ledger.secrets, "choice", return_value=10),
        ):
            challenge = self.request(variable_digits=True)
        self.assertEqual(draw.call_count, 5)
        draw.assert_called_with(10**10)
        self.assertEqual(challenge["code"], "0182736459")
        self.call(
            "verify", status=403, code=challenge["code"][1:], challenge=challenge["challenge"]
        )
        self.call("verify", **challenge)

    def test_pre_release_challenge_can_be_used_only_once(self):
        for code in ("00226183", "018273645"):
            with patch.object(ledger, "_expense_code", return_value=code):
                nonce = self.call("request")["challenge"]
            self.call("verify", code=code, challenge=nonce)
            self.call("verify", status=403, code=code, challenge=nonce)
            self.now += 61

    def test_resend_replaces_previous_challenge_and_does_not_accept_partial_input(self):
        original = self.request()
        self.now += 61
        second = self.request()
        self.call("verify", status=403, **original)
        for invalid in ("", "12345", "1234567", "12345678901", "1234 5678", 123456789):
            self.call("verify", status=400, code=invalid, challenge=second["challenge"])
        self.call("verify", **second)

    def unlock(self, who="a"):
        challenge = self.request(who)
        access = self.call("verify", who, **challenge)
        self.call("verify", who, 403, **challenge)
        return access["grant"]

    def configure_window(self, start=None):
        digest = ledger._digest(self.owner + ":fake@example.invalid")
        os.environ["INSIGHTFLOW_EXPENSE_TEST"] = f"{start or self.now}:{digest}"

    def test_temporary_access_is_session_bound_and_cannot_slide(self):
        self.configure_window()
        opened = self.call("request", accept_session=True)
        self.assertTrue(opened["testing"])
        self.assertFalse(opened["renewable"])
        self.assertEqual(opened["seconds"], 86400)
        grant = opened["grant"]
        self.assertFalse(self.mail)
        self.now += 601
        self.call("budget", grant=grant, paise=2500)
        self.assertEqual(self.call("list", grant=grant)["budget"], 2500)
        self.call("list", "a2", status=403, grant=grant)
        self.call("list", "b", status=403, grant=grant)
        self.call("renew", status=403, grant=grant)
        with patch.object(ledger, "_account", return_value="other@example.invalid"):
            self.call("list", status=403, grant=grant)
        with patch.object(ledger, "_account", return_value=None):
            self.call("request", status=401, accept_session=True)
            self.call("list", status=401, grant=grant)
        self.call("lock", grant=grant)
        self.call("list", status=403, grant=grant)
        self.now += 86400 - 602
        last = self.call("request", accept_session=True)
        self.assertEqual(last["seconds"], 1)
        self.call("list", grant=last["grant"])
        self.now += 1
        self.call("list", status=403, grant=last["grant"])
        self.call("renew", status=403, grant=last["grant"])
        self.assertFalse(self.mail)
        otp = self.request(accept_session=True)
        self.call("verify", **otp)

    def test_owner_window_cannot_be_requested_by_another_account_or_by_payload(self):
        self.configure_window()
        self.request("b", accept_session=True, owner_id=self.owner, testing=True)
        self.request()  # A previous website version always uses the email flow.
        self.assertEqual(len(self.mail), 2)
        grant = self.call("request", accept_session=True)["grant"]
        self.call("list", grant=grant)
        os.environ["INSIGHTFLOW_EXPENSE_TEST"] = ""
        self.call("list", status=403, grant=grant)
        self.call("request", status=429, accept_session=True)  # resend limits stay intact
        self.now += 61
        self.request(accept_session=True, testing=True, owner_id=self.owner, grant=grant)

    def test_future_malformed_and_mismatched_windows_require_otp(self):
        self.configure_window(self.now + 1)
        self.request(accept_session=True)
        for setting in ("1", "invalid", f"{self.now}:" + "0" * 64):
            self.now += 61
            os.environ["INSIGHTFLOW_EXPENSE_TEST"] = setting
            self.request(accept_session=True)

    def test_starting_a_test_session_invalidates_pending_codes_and_earlier_grants(self):
        self.configure_window()
        challenge = self.request()
        first = self.call("request", accept_session=True)["grant"]
        self.call("verify", status=403, **challenge)
        second = self.call("request", accept_session=True)["grant"]
        self.call("list", status=403, grant=first)
        self.call("list", grant=second)
        self.now += 61
        normal = self.unlock()
        self.call("list", status=403, grant=second)
        self.call("list", grant=normal)
        self.call("renew", grant=normal)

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

    def test_topics_are_per_account_and_require_a_live_grant(self):
        a, b = self.unlock(), self.unlock("b")
        self.call("create_topic", "b", 403, grant=a, ledger="Other")
        first = self.call("create_topic", grant=a, ledger="Travel Expense", owner_id=self.other)
        self.assertEqual(first["topics"], {"Travel Expense": "/travel"})
        self.assertEqual(first["selected_topic"], "Travel Expense")
        self.assertEqual(self.call("list", "b", grant=b, owner_id=self.owner)["topics"], {})
        second = self.call("create_topic", "b", grant=b, ledger="Travel")
        self.assertEqual(second["topics"], {"Travel": "/travel"})
        self.call("create_topic", grant=a, ledger="  travel   expense  ")
        self.assertEqual(self.call("list", grant=a)["topics"], first["topics"])
        self.call("lock", grant=a)
        self.call("create_topic", status=403, grant=a, ledger="Locked")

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
        self.assertEqual(sheet, {"entries": [dict(row, revision=1, ledger="Personal")], "budget": 50000, "balances": {"Personal": -1234}, "topics": {"Personal": "/personal"}})
        self.call("add", grant=a, status=409, **row)
        self.assertEqual(
            self.call("list", "b", grant=b, owner_id=self.owner), {"entries": [], "budget": 0, "balances": {}, "topics": {}}
        )
        self.assertFalse(self.call("list", month="2027-01", grant=a)["entries"])
        for action in ("edit", "remove"):
            self.call(action, "b", 409, grant=b, owner_id=self.owner, revision=1, **row)
        row.update(kind="income", paise=4321)
        edited = self.call("edit", grant=a, revision=1, **row)
        self.assertEqual(edited["entries"], [dict(row, revision=2, ledger="Personal")])
        self.call("remove", status=409, grant=a, revision=1, **row)
        self.assertFalse(self.call("remove", grant=a, revision=2, **row)["entries"])

    def test_input_and_signed_out(self):
        for amount in (False, 1.1, -1, "10", 100000000000):
            with self.assertRaises(ValueError):
                ledger._amount(amount)
        with patch.object(ledger, "_account", return_value=None):
            self.call("request", status=401)
            self.assertFalse(self.mail)
