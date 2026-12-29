"""Exercise the literal DDL shipped by LedgerSchema.swift with the system SQLite engine.

These are database checks. The Swift adapter, parser and device protections need native tests.
"""
import json
from pathlib import Path
import re
import sqlite3
import tempfile
import textwrap
import unittest


SCHEMA = Path(__file__).resolve().parents[1] / "Evermind/Storage/LedgerSchema.swift"
match = re.search(r'static let v1 = """\n(.*?)\n\s*"""', SCHEMA.read_text(encoding="utf-8"), re.S)
if match is None:
    raise RuntimeError("Cannot find the embedded native v1 DDL")
DDL = textwrap.dedent(match[1])


class NativeSchemaTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.path = Path(folder.name) / "payments.sqlite"
        self.db = self.connect()
        self.db.executescript("BEGIN IMMEDIATE;\n" + DDL + "\nCOMMIT;")
        self.assertEqual(self.db.execute("PRAGMA journal_mode=WAL").fetchone()[0], "wal")

    def connect(self):
        db = sqlite3.connect(self.path)
        self.addCleanup(db.close)
        db.execute("PRAGMA foreign_keys=ON")
        db.execute("PRAGMA recursive_triggers=ON")
        db.execute("PRAGMA synchronous=FULL")
        return db

    def tearDown(self):
        self.assertEqual(self.db.execute("PRAGMA foreign_key_check").fetchall(), [])
        self.assertEqual(self.db.execute("PRAGMA integrity_check").fetchall(), [("ok",)])

    def receive(self, key, kind="add", target=None):
        draft = None if kind == "void" else json.dumps({"id": key, "item": "Milk", "amount": "2"})
        self.db.execute("INSERT INTO receipts VALUES (?,?,?,?,1,'UTC','en_US')", (key, kind, target, draft))

    def choose(self):
        self.db.execute("INSERT INTO currency VALUES(1,'USD',2)")

    def header(self, key, payment, line, amount, target=None, day="2026-02-01"):
        return self.db.execute("""
            INSERT INTO revisions(operation_id,payment_id,replaces,recorded_ms,paid_day,code,scale,total_minor,line_id)
            VALUES (?,?,?,42,?,'USD',2,?,?)
            """, (key, payment, target, day, amount, line)).lastrowid

    def line(self, revision, line, amount):
        self.db.execute("""
            INSERT INTO lines(revision,line_id,raw_label,item_key,amount_minor)
            VALUES (?,?,'Milk','milk',?)
            """, (revision, line, amount))

    def pending(self):
        return self.db.execute("SELECT operation_id FROM pending ORDER BY arrival").fetchall()

    def test_native_identity_and_restart(self):
        self.assertEqual(self.db.execute("PRAGMA application_id").fetchone(), (0x45564C44,))
        self.assertEqual(self.db.execute("PRAGMA user_version").fetchone(), (1,))
        with self.db:
            self.receive("a")
            self.receive("b")
        self.db.close()
        self.assertEqual(self.path.read_bytes()[68:72], b"EVLD")
        self.db = self.connect()
        self.assertEqual(self.pending(), [("a",), ("b",)])
        self.assertEqual(self.db.execute("SELECT * FROM currency").fetchall(), [])
        with self.db:
            self.choose()
            for key in ("a", "b"):
                revision = self.header(key, key, key, 200)
                self.line(revision, key, 200)
        self.assertEqual(self.pending(), [])
        self.assertEqual(self.db.execute("SELECT sum(total_minor) FROM active_purchases").fetchone(), (400,))
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.choose()
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.header("a", "a", "a", 200)

    def test_failed_confirmation_restores_entire_queue(self):
        with self.db:
            self.receive("a")
            self.receive("b")
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.choose()
            self.line(self.header("a", "a", "a", 200), "a", 200)
            self.header("b", "b", "b", 200)  # Deferred FK must fail at commit.
        self.assertEqual(self.pending(), [("a",), ("b",)])
        for table in ("currency", "revisions", "lines"):
            self.assertEqual(self.db.execute(f"SELECT * FROM {table}").fetchall(), [])

    def test_wrong_missing_and_extra_lines(self):
        with self.db:
            self.receive("a")
            self.choose()
        for line, amount in [("different", 200), ("milk", 201)]:
            with self.assertRaises(sqlite3.IntegrityError), self.db:
                self.line(self.header("a", "a", "milk", 200), line, amount)
        with self.db:
            rev = self.header("a", "a", "milk", 200)
            self.line(rev, "milk", 200)
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.line(rev, "milk", 200)
        self.assertEqual(self.db.execute("SELECT quantity_decimal, unit FROM lines").fetchone(), (None, None))

    def test_correction_and_void_preserve_the_chain(self):
        with self.db:
            self.choose()
            self.receive("a")
            origin = self.header("a", "a", "L", 200)
            self.line(origin, "L", 200)
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.receive("edit", "edit", origin)
            self.header("edit", "a", "wrong", 300, origin)
        with self.db:
            self.receive("edit", "edit", origin)
            next_rev = self.header("edit", "a", "L", 300, origin, "2026-03-01")
            self.line(next_rev, "L", 300)
        self.assertEqual(self.db.execute("SELECT payment_id,line_id,paid_day,total_minor FROM active_purchases")
                         .fetchall(), [("a", "L", "2026-03-01", 300)])
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.receive("stale", "void", origin)
            self.header("stale", "a", None, None, origin)
        with self.db:
            self.receive("undo", "void", next_rev)
            void = self.header("undo", "a", None, None, next_rev)
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.line(void, "L", 300)
        self.assertEqual(self.db.execute("SELECT * FROM active_purchases").fetchall(), [])
        self.assertEqual(self.db.execute("SELECT replaces,total_minor FROM revisions ORDER BY seq").fetchall(),
                         [(None, 200), (origin, 300), (next_rev, None)])
        for table in ("receipts", "revisions", "lines"):
            with self.assertRaises(sqlite3.IntegrityError), self.db:
                self.db.execute(f"DELETE FROM {table}")
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.db.execute("UPDATE revisions SET total_minor=10")
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.db.execute("INSERT OR REPLACE INTO lines SELECT * FROM lines")

    def test_discard_is_terminal_and_scoped(self):
        with self.db:
            self.receive("a")
            self.receive("b")
            self.db.execute("INSERT INTO discarded VALUES('a', 123)")
            self.choose()
        self.assertEqual(self.pending(), [("b",)])
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.header("a", "a", "L", 200)
        with self.db:
            self.line(self.header("b", "b", "M", 200), "M", 200)
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.db.execute("INSERT INTO discarded VALUES('b', 123)")

    def test_invalid_headers(self):
        with self.db:
            self.receive("a")
            self.choose()
        for amount, day in [(0, "2026-01-01"), (2.5, "2026-01-01"), (100, "2026-02-29")]:
            with self.subTest(amount=amount, day=day), self.assertRaises(sqlite3.IntegrityError), self.db:
                self.header("a", "a", "L", amount, day=day)
        self.assertEqual(self.pending(), [("a",)])

    def upgrade(self, *, fail=False):
        sql = re.search(r'static let v2 = """\n(.*?)\n\s*"""', SCHEMA.read_text(encoding="utf-8"), re.S)
        self.assertIsNotNone(sql)
        self.assertFalse(self.db.in_transaction)
        with self.db:
            self.db.executescript("BEGIN IMMEDIATE;\n" + textwrap.dedent(sql[1]))
            self.db.execute("PRAGMA user_version = 2")
            self.assertEqual(self.db.execute("PRAGMA foreign_key_check").fetchall(), [])
            self.assertEqual(self.db.execute("PRAGMA quick_check").fetchall(), [("ok",)])
            if fail:
                raise RuntimeError("interrupt upgrade")

    def test_v2_migrates_full_history_and_recovers_after_rollback(self):
        with self.db:
            self.choose()
            self.receive("milk")
            self.line(self.header("milk", "milk", "L", 200), "L", 200)
            self.receive("edit", "edit", 1)
            self.line(self.header("edit", "milk", "L", 300, 1), "L", 300)
            self.receive("tea")
            self.line(self.header("tea", "tea", "T", 150), "T", 150)
            self.receive("undo", "void", 3)
            self.header("undo", "tea", None, None, 3)
            self.receive("discard")
            self.db.execute("INSERT INTO discarded VALUES('discard', 123)")
            self.receive("interrupted")
        def history():
            return [self.db.execute(f"SELECT * FROM {table} ORDER BY 1").fetchall()
                    for table in ("receipts", "revisions", "lines", "discarded", "active_purchases", "pending")]

        original = history()
        with self.assertRaisesRegex(RuntimeError, "interrupt upgrade"):
            self.upgrade(fail=True)
        self.db.close()
        self.db = self.connect()
        self.assertEqual(self.db.execute("PRAGMA user_version").fetchone(), (1,))
        self.assertEqual(self.db.execute("SELECT * FROM currency").fetchall(), [(1, "USD", 2)])
        self.assertEqual(history(), original)
        self.upgrade()
        token = self.db.execute("SELECT token FROM ledger_identity WHERE singleton=1").fetchone()
        self.assertRegex(token[0], r"^[0-9a-f]{32}$")
        self.db.close()
        self.db = self.connect()
        self.assertEqual(history(), original)
        self.assertEqual(self.db.execute("SELECT token FROM ledger_identity").fetchone(), token)
        self.assertEqual(self.db.execute("PRAGMA user_version").fetchone(), (2,))
        self.assertEqual(self.db.execute(
            "SELECT (SELECT count(*) FROM default_currency) = EXISTS(SELECT 1 FROM currency)").fetchone(), (1,))
        self.assertEqual(self.db.execute("SELECT * FROM default_currency").fetchone(), (1, "USD"))
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.db.execute("INSERT INTO currency VALUES('JPY', 0)")
            self.db.execute("UPDATE default_currency SET code = 'JPY'")
        self.assertEqual(self.pending(), [("interrupted",)])

    def test_v2_multiple_codes_preserve_scale_and_revision_currency(self):
        self.upgrade()
        self.assertEqual(self.db.execute("SELECT * FROM default_currency").fetchall(), [])
        with self.db:
            self.db.execute("INSERT INTO currency VALUES ('USD', 2), ('JPY', 0)")
            self.db.execute("INSERT INTO default_currency VALUES (1, 'USD')")
            self.receive("a")
            self.line(self.header("a", "a", "A", 200), "A", 200)
            self.db.execute("UPDATE default_currency SET code='JPY'")
            self.receive("b")
            self.db.execute("""
                INSERT INTO revisions(operation_id,payment_id,recorded_ms,paid_day,code,scale,total_minor,line_id)
                VALUES ('b','b',45,'2026-02-02','JPY',0,200,'B')
                """)
            self.line(2, "B", 200)
            self.receive("correction", "edit", 1)
            self.line(self.header("correction", "a", "A", 250, 1), "A", 250)
        self.assertEqual(self.db.execute("SELECT code, scale, total_minor FROM active_purchases ORDER BY code")
                         .fetchall(), [("JPY", 0, 200), ("USD", 2, 250)])
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.receive("stale")
            self.header("stale", "stale", "C", 123)
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.receive("wrong", "edit", 2)
            self.header("wrong", "b", "B", 130, 2)
        for sql in ("INSERT INTO currency VALUES ('USD', 3)", "UPDATE currency SET scale=1 WHERE code='USD'",
                    "DELETE FROM default_currency", "UPDATE ledger_identity SET token=lower(hex(randomblob(16)))",
                    "DELETE FROM ledger_identity"):
            with self.subTest(sql=sql), self.assertRaises(sqlite3.IntegrityError), self.db:
                self.db.execute(sql)

    def test_v3_recovers_upgrade_keeps_messages_and_pins_a_delayed_reply(self):
        with self.db:
            self.choose()
            self.receive("old")
            self.line(self.header("old", "old", "L", 200), "L", 200)
        self.upgrade()
        source = re.search(r'static let v3 = """\n(.*?)\n\s*"""', SCHEMA.read_text(), re.S)
        script = "BEGIN IMMEDIATE;\n" + textwrap.dedent(source[1]) + "\nPRAGMA user_version = 3;"
        self.db.executescript(script)
        self.db.rollback()
        self.assertEqual(self.db.execute("PRAGMA user_version").fetchone(), (2,))
        self.assertEqual(self.db.execute("SELECT total_minor FROM active_purchases").fetchall(), [(200,)])
        with self.db:
            self.db.executescript(script)
            self.db.execute("""
                INSERT INTO chat_messages(id,input,received_ms,time_zone,bound_code,state)
                VALUES ('m','{"id":"m","text":"Bread ?"}',1,'UTC','USD','posted')
                """)
            self.db.execute("INSERT INTO chat_parts(id,message_id,position,item) VALUES('b','m',0,'Bread')")
            self.db.execute("INSERT INTO currency VALUES('JPY',0)")
            self.db.execute("UPDATE default_currency SET code='JPY'")
            self.receive("reply")
            self.db.execute("UPDATE chat_parts SET reply_id='r', reply_text='1', operation_id='reply'")
            self.line(self.header("reply", "reply", "B", 100), "B", 100)
        for sql in ("UPDATE chat_messages SET state='received'", "UPDATE chat_messages SET bound_code='JPY'",
                    "UPDATE chat_parts SET reply_text='200'", "UPDATE chat_parts SET operation_id=NULL",
                    "DELETE FROM chat_parts", "DELETE FROM chat_messages"):
            with self.assertRaises(sqlite3.IntegrityError), self.db:
                self.db.execute(sql)
        with self.assertRaises(sqlite3.IntegrityError), self.db:
            self.receive("wrong")
            self.header("wrong", "wrong", "W", 10)
