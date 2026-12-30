import csv
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from dataset import Row
from v3_data import audit, load, records, split
from v3_evaluate import measure_group, review_csv


class V3Tests(unittest.TestCase):
    def test_public_examples_and_pairs_do_not_overlap_the_frozen_sets(self):
        counts = audit()
        self.assertEqual([counts[k] for k in ("sentences", "answers", "hardware", "banking", "language")],
                         [35, 38, 7, 117, 800])
        self.assertEqual([counts[k] for k in ("owners", "train", "heldout", "generated")],
                         [694, 1285, 147, 1680])
        self.assertEqual(counts["generated"], 2 * sum(r.label == "purchase" for r in load("pairs")))

    def test_account_not_repo_or_price_determines_assignment(self):
        self.assertEqual(split("ExampleAccount"), split("exampleACCOUNT"))
        train, held = [{r["repo"].split("/")[0].casefold() for r in records(name)}
                       for name in ("train", "heldout")]
        self.assertTrue(train and held)
        self.assertFalse(train & held)

    def test_fixed_cutoff_control_does_not_change_either_model(self):
        def model(cutoff):
            return dict(features="mixed", weights={}, bias=[3] + [0] * 9, cutoff=cutoff)

        models = {"v2": model(0.65), "candidate": model(0.9)}
        rows = [Row("a", "purchase", "a"), Row("b", "plan", "b")]
        report = measure_group(models, rows)
        self.assertEqual(report["candidate"]["captured"], 0)
        self.assertEqual(report["atV2Cutoff"]["captured"], 1)
        self.assertEqual(report["atV2Cutoff"]["false"], 1)
        self.assertEqual(report["changes"]["purchases"]["regressed"], ["a"])
        self.assertEqual(report["changes"]["holds"]["corrected"], ["b"])
        self.assertEqual(models["candidate"]["cutoff"], 0.9)


    def test_review_keeps_text_in_credited_files_and_preserves_predictions(self):
        models = {"example": dict(features="mixed", weights={}, bias=[8] + [0] * 9, cutoff=0.7)}
        rows = {"example_set": [Row("A", "plan", "private example")]}
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "review.csv"
            review_csv(path, models, rows)
            with path.open(encoding="utf-8") as stream:
                entry, = csv.DictReader(stream)
            self.assertNotIn("private example", entry.values())
            self.assertEqual(entry["example_decision"], "purchase")
            self.assertEqual(entry["expected"], "plan")
            self.assertEqual(entry["group"], "example_set")
            self.assertEqual(entry["id"], "A")
            with self.assertRaises(FileExistsError):
                review_csv(path, models, rows)
