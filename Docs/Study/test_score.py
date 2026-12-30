"""Only synthetic fixtures. Run from the repo with unittest discover -s Docs/Study."""
import csv
from datetime import date
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

import score


class CohortTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        self.today = date(2026, 2, 1)
        self.writer = {"writer_code": "test-writer", "permission": "TEST", "form_version": "1",
                       "consent_date": "2026-01-01", "withdraw_by": "2026-01-10",
                       "delete_by": "2026-03-01", "deck": "A", "split": "test", "status": "active"}
        self.response = {"message_id": "only-id", "writer_code": "test-writer", "card_id": "C01",
                         "actual_wording": "fictional peach lemonade 3.45"}
        self.label = {"message_id": "only-id", "reviewer_code": "r1", "intent": "purchase",
                      "actual_wording": self.response["actual_wording"]}

    def prepare(self, duplicate=False):
        for name, row in (("private/Permissions", self.writer), ("private/Responses", self.response),
                          ("review/Final", self.label)):
            path = self.folder / (name + ".csv")
            path.parent.mkdir(exist_ok=True)
            with path.open("w", encoding="utf-8", newline="") as out:
                writer = csv.DictWriter(out, fieldnames=row.keys())
                writer.writeheader()
                writer.writerow(row)
                if duplicate:
                    writer.writerow(row)
        return score.cohort(self.folder, self.today)

    def test_only_aggregate_statistics(self):
        report = score.aggregate(*self.prepare())
        self.assertEqual((report["writers"], report["messages"]), (1, 1))
        for text in ["test-writer", "only-id", "lemonade"]:
            self.assertNotIn(text, json.dumps(report))

    def test_consent_and_split_checks(self):
        for field, value in [("permission", "DECLINE"), ("permission", ""), ("status", "withdrawn"),
                             ("split", "train"), ("split", "dev"), ("deck", "B"),
                             ("withdraw_by", "2026-02-01"), ("delete_by", "2026-02-01")]:
            with self.subTest(field=field, value=value):
                initial = self.writer[field]
                self.writer[field] = value
                with self.assertRaises(ValueError):
                    self.prepare()
                self.writer[field] = initial

    def test_review_and_repeated_ids(self):
        with self.assertRaises(ValueError):
            self.prepare(duplicate=True)
        self.label["actual_wording"] = "Different"
        with self.assertRaises(ValueError):
            self.prepare()

    def test_no_public_study_records(self):
        with self.assertRaises(ValueError):
            score.cohort(Path(__file__).parent, self.today)
