import unittest

from dataset import Row
from v3_data import audit, load, records, split
from v3_evaluate import measure_group


class V3Tests(unittest.TestCase):
    def test_public_examples_and_pairs_do_not_overlap_the_frozen_sets(self):
        counts = audit()
        self.assertEqual([counts[k] for k in ("sentences", "answers", "hardware", "banking", "language")],
                         [35, 38, 7, 117, 800])
        self.assertGreater(counts["generated"], 0)
        self.assertGreater(counts["heldout"], 0)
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
