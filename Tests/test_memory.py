"""Exercise the actual storage SQL with synthetic data and standard-library SQLite."""
import json
import sqlite3
import tempfile
import unittest
from pathlib import Path

MEMORY = Path(__file__).resolve().parents[1] / "Memory"
MIGRATION, RECEIVE, SPENDING, STAGE, DECIDE, FINISH, HISTORY = (
    (MEMORY / name).read_text(encoding="utf-8")
    for name in ("001_expenses.sql", "receive.sql", "spending.sql",
                 "stage.sql", "decide.sql", "finish.sql", "history.sql")
)
DAY = "2026-02-01"


class MemoryTests(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.path = Path(directory.name) / "ledger.db"
        self.db = self.connect()
        self.db.executescript(MIGRATION)

    def connect(self):
        db = sqlite3.connect(self.path)
        self.addCleanup(db.close)
        db.row_factory = sqlite3.Row
        db.execute("PRAGMA foreign_keys = ON")
        db.execute("PRAGMA recursive_triggers = ON")
        self.assertEqual(db.execute("PRAGMA journal_mode = WAL").fetchone()[0], "wal")
        db.execute("PRAGMA synchronous = FULL")
        return db

    def tearDown(self):
        self.assertEqual(self.db.execute("PRAGMA foreign_key_check").fetchall(), [])
        self.assertEqual(self.db.execute("PRAGMA integrity_check").fetchone()[0], "ok")

    def receive(self, message, body, thread="a", clock=123, reply_to=None):
        with self.db:
            self.db.execute(RECEIVE, dict(id=message, body=body, thread_id=thread,
                                          received_ms=clock, time_zone="Asia/Karachi", locale="en_PK", reply_to=reply_to))

    def stage(self, message, item, part=0, day=DAY, target=None):
        key = f"{message}/{part}"
        self.db.execute(STAGE, dict(id=key, message_id=message, part=part, item_key=item,
                                    paid_day=day, expected_revision=target, reason="review"))
        return key

    def seal(self, message):
        self.db.execute(FINISH, dict(message_id=message))

    def decide(self, key, evidence, item=None, amount=None, day=DAY, currency="PKR",
               action="save", target=None):
        if action != "save":
            item = day = currency = amount = None
        return self.db.execute(DECIDE, dict(
            proposal_id=key, evidence_id=evidence, decided_ms=456, action=action,
            replaces=target, item_key=item, paid_day=day, currency=currency,
            amount_minor=amount)).lastrowid

    def save(self, message, item, amount, day=DAY, currency="PKR", thread="a", target=None):
        self.receive(message, f"Paid {amount} minor units for {item}", thread)
        with self.db:
            key = self.stage(message, item, day=day, target=target)
            seq = self.decide(key, message, item, amount, day, currency, target=target)
            self.seal(message)
        return seq

    def read(self, *items, start=None, end=None, through=None, db=None):
        rows = (db or self.db).execute(
            SPENDING, dict(items=json.dumps(items), start_day=start, end_day=end, through=through))
        result = {k: [] for k in ("purchase", "subtotal", "pending", "missing",
                                  "unprocessed", "snapshot")}
        for row in rows:
            result[row["kind"]].append(row)
        result["totals"] = {r["currency"]: r["amount_minor"] for r in result["subtotal"]}
        result["sources"] = {(r["message_id"], r["part"]) for r in result["purchase"]}
        return result

    def test_all_requested_sources_even_with_equal_price_distractor(self):
        self.save("one", "onions", 34000)
        self.save("two", "carrots", 28000, thread="b")
        self.save("wrong", "flour", 28000)
        answer = self.read("onions", "carrots", "onions")
        self.assertEqual(answer["totals"], {"PKR": 62000})
        self.assertEqual(answer["sources"], {("one", 0), ("two", 0)})
        self.assertFalse(answer["missing"])
        self.save("third", "onions", 5000)
        self.assertEqual(self.read("onions", "carrots")["totals"], {"PKR": 67000})

    def test_unknown_item_is_a_gap_not_a_zero(self):
        self.save("m", "onions", 34000)
        answer = self.read("onions", "carrots")
        self.assertEqual([r["item_key"] for r in answer["missing"]], ["carrots"])
        self.assertEqual(self.read("carrots")["totals"], {})

    def test_capture_survives_reopen_and_retry_without_changing_clock(self):
        body = "🥛 دودھ 300"
        self.receive("m", body)
        self.db.close()
        self.db = self.connect()
        self.receive("m", body, clock=999)
        self.assertEqual(len(self.read()["unprocessed"]), 1)
        self.assertEqual(tuple(self.db.execute("SELECT body, received_ms FROM messages").fetchone()),
                         (body, 123))
        for content, thread in [(body + "0", "a"), (body, "different")]:
            with self.assertRaises(sqlite3.IntegrityError):
                self.receive("m", content, thread)
        self.receive("new", body)
        self.assertEqual(len(self.read()["unprocessed"]), 2)

    def test_partial_message_reply_and_review_scope(self):
        self.receive("m", "Paid 200 for milk and bought bread too")
        with self.db:
            self.decide(self.stage("m", "milk"), "m", "milk", 20000)
            key = self.stage("m", "bread", 1)
            self.seal("m")
        self.assertFalse(self.read("milk")["pending"])
        self.assertEqual(len(self.read()["pending"]), 1)
        self.assertEqual(self.read()["totals"], {"PKR": 20000})
        self.assertFalse(self.read(start="2026-03-01")["pending"])
        self.receive("reply", "Bread was 100", reply_to=key)
        with self.db:
            self.decide(key, "reply", "bread", 10000)
            self.seal("reply")
        self.db.close()
        self.db = self.connect()
        answer = self.read()
        self.assertEqual(answer["totals"], {"PKR": 30000})
        self.assertEqual(answer["sources"], {("m", 0), ("m", 1)})
        self.assertEqual(self.read("bread")["purchase"][0]["evidence_id"], "reply")
        self.assertFalse(answer["pending"] or answer["unprocessed"])
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.decide(key, "reply", "bread", 10000)
        self.assertEqual(self.read()["totals"], {"PKR": 30000})

    def test_rollback_leaves_original_capture_recoverable(self):
        self.receive("m", "milk and bread")
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.decide(self.stage("m", "milk"), "m", "milk", 20000)
            self.decide(self.stage("m", "bread", 1), "m", "bread", -10)
            self.seal("m")
        self.assertFalse(self.read()["purchase"] or self.read()["pending"])
        self.assertEqual(len(self.read()["unprocessed"]), 1)

    def test_other_chat_and_late_answer_cannot_revive_cancelled_purchase(self):
        self.receive("m", "Two cartons for 300")
        with self.db:
            key = self.stage("m", "cartons")
            self.seal("m")
        self.receive("x", "Each", thread="b", reply_to=key)
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.decide(key, "x", "cartons", 60000)
        self.receive("cancel", "Cancel", reply_to=key)
        with self.db:
            self.decide(key, "cancel", action="discard")
            self.seal("cancel")
        self.receive("late", "Each", reply_to=key)
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.decide(key, "late", "cartons", 60000)
        self.assertFalse(self.read()["totals"] or self.read()["pending"])

    def test_history_resolves_revisions_before_filtering(self):
        self.save("a", "onions", 34000)
        original = self.save("b", "carrots", 28000)
        before = self.read()["snapshot"][0]["revision"]
        corrected = self.save("c", "carrots", 25000, target=original)
        self.assertEqual(self.read()["totals"], {"PKR": 59000})
        self.assertEqual(self.read(through=before)["totals"], {"PKR": 62000})
        moved = self.save("d", "beans", 25000, day="2026-03-01", target=corrected)
        self.assertEqual(self.read(end="2026-03-01")["totals"], {"PKR": 34000})
        self.assertEqual(self.read(start="2026-03-01")["totals"], {"PKR": 25000})
        self.assertFalse(self.read("carrots")["purchase"])
        self.receive("undo", "Undo beans")
        with self.db:
            key = self.stage("undo", "beans", target=moved)
            self.decide(key, "undo", action="void", target=moved)
            self.seal("undo")
        self.assertEqual(self.read()["totals"], {"PKR": 34000})
        self.assertEqual(self.read(through=before)["sources"], {("a", 0), ("b", 0)})

    def test_revision_traces_back_to_original_and_clarification(self):
        self.receive("m", "I bought bread")
        with self.db:
            key = self.stage("m", "bread")
            self.seal("m")
        self.receive("r", "200", reply_to=key)
        with self.db:
            original = self.decide(key, "r", "bread", 20000)
            self.seal("r")
        changed = self.save("edit", "bread", 15000, target=original)
        history = self.db.execute(HISTORY, dict(revision=changed)).fetchall()
        self.assertEqual([r["amount_minor"] for r in history], [15000, 20000])
        self.assertEqual(history[1]["original_text"], "I bought bread")
        self.assertEqual(history[1]["evidence_text"], "200")
        frozen = self.db.execute(HISTORY, dict(revision=original)).fetchall()
        self.assertEqual([r["seq"] for r in frozen], [original])

    def test_competing_edits_and_pending_scope(self):
        original = self.save("m", "carrots", 28000)
        self.receive("edit", "It was beans in March")
        with self.db:
            key = self.stage("edit", "beans", day="2026-03-01", target=original)
            self.seal("edit")
        self.assertTrue(self.read("carrots", end="2026-03-01")["pending"])
        self.assertTrue(self.read("beans", start="2026-03-01")["pending"])
        self.assertFalse(self.read("beans", end="2026-03-01")["pending"])
        self.save("winner", "carrots", 25000, target=original)
        self.receive("approve", "Yes", reply_to=key)
        for target in (None, original):
            with self.assertRaises(sqlite3.IntegrityError), self.db:
                self.decide(key, "approve", "beans", 28000, target=target)
        self.assertEqual(self.read()["totals"], {"PKR": 25000})

    def test_sealed_question_and_immutable_history(self):
        self.receive("q", "How much did I pay?")
        with self.db:
            self.seal("q")
        self.assertFalse(self.read()["unprocessed"])
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.stage("q", "milk")
        self.save("m", "milk", 300)
        for table in ("messages", "processed", "proposals", "decisions"):
            with self.assertRaises(sqlite3.IntegrityError), self.db:
                self.db.execute(f"DELETE FROM {table}")
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.db.execute("UPDATE decisions SET amount_minor = 1")

    def test_live_snapshot_and_historical_watermark(self):
        self.save("a", "onions", 34000)
        self.receive("b", "Carrots")
        with self.db:
            key = self.stage("b", "carrots")
            self.seal("b")
        reader = self.connect()
        reader.execute("BEGIN")
        before = self.read(db=reader)
        self.receive("c", "280", reply_to=key)
        with self.db:
            self.decide(key, "c", "carrots", 28000)
            self.seal("c")
        same = self.read(db=reader)
        self.assertEqual(same["totals"], before["totals"])
        self.assertEqual(same["totals"], {"PKR": 34000})
        self.assertEqual(len(same["pending"]), 1)
        reader.commit()
        self.assertEqual(self.read(db=reader)["totals"], {"PKR": 62000})
        self.assertFalse(self.read(db=reader)["pending"])

    def test_source_and_evidence_must_finish_atomically(self):
        self.receive("m", "milk")
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            key = self.stage("m", "milk")
            self.decide(key, "m", "milk", 20000)
        self.assertEqual(len(self.read()["unprocessed"]), 1)
        self.assertFalse(self.read()["purchase"])
        with self.db:
            key = self.stage("m", "milk")
            self.seal("m")
        self.receive("answer", "200", reply_to=key)
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.decide(key, "answer", "milk", 20000)
        self.assertEqual(len(self.read()["pending"]), 1)
        self.assertEqual(len(self.read()["unprocessed"]), 1)

    def test_unrelated_reply_in_same_thread_cannot_resolve_a_draft(self):
        self.receive("m", "milk and bread")
        with self.db:
            milk = self.stage("m", "milk")
            bread = self.stage("m", "bread", 1)
            self.seal("m")
        self.receive("answer", "100", reply_to=bread)
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.decide(milk, "answer", "milk", 10000)
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.stage("answer", "bread")
        with self.db:
            self.decide(bread, "answer", "bread", 10000)
            self.seal("answer")
        self.assertEqual(self.read()["sources"], {("m", 1)})
        self.assertEqual(len(self.read()["pending"]), 1)

    def test_invalid_money_and_date_never_commit(self):
        for i, args in enumerate([dict(currency="PKR\\x00extra"), dict(currency="pkr"),
                                  dict(day="2026-02-30"), dict(day="2026-2-1"),
                                  dict(amount=1.1), dict(amount=0)]):
            with self.subTest(args=args), self.assertRaises(sqlite3.IntegrityError):
                self.save(str(i), "milk", **{"amount": 1000, **args})
        self.assertFalse(self.read()["totals"])

    def test_selective_recall_across_ten_thousand_expenses(self):
        # Compare with an independent calculation. Equal prices and similar
        # names make a correct number alone insufficient evidence.
        expected = {}
        totals = {"PKR": 0, "USD": 0}
        with self.db:
            for i in range(10000):
                item = ("milk", "milk powder", "coffee", "tea", "iced tea")[i % 5]
                day = f"2026-02-{i % 28 + 1:02}"
                currency = "USD" if i % 11 == 0 else "PKR"
                minor = 100 * (i % 23 + 1)
                source = f"m{i}"
                self.db.execute(RECEIVE, dict(id=source, thread_id=str(i % 31),
                                             body=f"{item} {minor} minor units",
                                             received_ms=i, time_zone="UTC",
                                             locale="en", reply_to=None))
                key = self.stage(source, item, day=day)
                self.decide(key, source, item, minor, day, currency)
                self.seal(source)
                if item in {"milk", "tea"} and "2026-02-09" <= day < "2026-02-12":
                    expected[source] = (item, currency, minor)
                    totals[currency] += minor
        self.db.close()
        self.db = self.connect()
        answer = self.read("milk", "tea", start="2026-02-09", end="2026-02-12")
        self.assertEqual(answer["totals"], totals)
        self.assertEqual(len(answer["purchase"]), len(expected))
        self.assertEqual({r["message_id"]: (r["item_key"], r["currency"], r["amount_minor"])
                          for r in answer["purchase"]}, expected)
        self.assertFalse(answer["pending"] or answer["unprocessed"] or answer["missing"])

    def test_currency_separation_and_integer_overflow(self):
        self.save("p", "milk", 20000)
        self.save("u", "milk", 150, currency="USD")
        self.assertEqual(self.read()["totals"], {"PKR": 20000, "USD": 150})
        self.save("large", "milk", 2**63 - 1)
        with self.assertRaisesRegex(sqlite3.OperationalError, "overflow"):
            self.read()


if __name__ == "__main__":
    unittest.main()
