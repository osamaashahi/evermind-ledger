import csv
import io
import json
from pathlib import Path
import random
from tempfile import TemporaryDirectory
import unittest
import zipfile

from context_features import vocabulary
from dataset import LABELS, Row
from independent import export
from model import features, tokens
from train import RESULTS
from v4_data import audit, training_sets
from v4_evaluate import exact_p, paired, rates
from v4_train import average, contrasts, operating_point


class V4Tests(unittest.TestCase):
    def test_inputs_are_frozen_and_disjoint_after_number_masking(self):
        counts = audit()
        self.assertEqual((counts["original"], counts["additions"]), (9520, 1542))
        self.assertEqual(counts["development"], {"original": 398, "extra": 328})
        self.assertEqual(sum(counts["evaluation"].values()), 2708 + 300)
        followup = audit(True)
        self.assertEqual(followup["additions"], counts["additions"] + 1270)
        self.assertEqual(followup["evaluation"]["followup"], 356)

    def test_one_development_set_cannot_make_up_for_the_other(self):
        dev = {"a": [Row("a", "purchase", "x")],
               "b": [Row("b", "purchase", "y"), Row("c", "purchase", "z")]}
        def vector(score):
            return [score, 1 - score] + [0] * 8
        predictions = {"a": [vector(.65)], "b": [vector(.8), vector(.9)]}
        floors = {"a": 1, "b": 1}
        self.assertIsNone(operating_point(dev, predictions, floors, [.7]))
        self.assertEqual(operating_point(dev, predictions, floors, [.7, .65])[:3], (0, -3, .65))

    def test_context_vocabulary_shares_rare_slots_and_normalizes_amounts(self):
        rows = [Row("p1", "purchase", "bought a bowl 2"), Row("p2", "purchase", "bought a hat 7")]
        common = vocabulary(rows, tokens, min_docs=2)
        self.assertNotIn("bowl", common)
        one = features("bought a bowl €2", "mixed", common)
        self.assertIn("frame3:a * #", one)
        self.assertIn("mark:money", one)
        self.assertEqual(one, features("bought a bowl ¥1200", "mixed", common))
        # The experimental context arm retains punctuation. Both frozen lexical
        # models use the original tokenizer and ignore numeric grouping.
        self.assertIn("mark:,", features("bought a bowl ¥1,200", "mixed", common))
        self.assertEqual(features("bought a bowl €2", "mixed"), features("bought a bowl ¥1,200", "mixed"))

    def test_paired_update_cancels_shared_features(self):
        rows = [Row("U1P", "purchase", "mine"), Row("U1N", "other_payer", "theirs")]
        update, = contrasts(rows, [([(0, 1), (1, 1)], 0), ([(0, 1), (2, 1)], 5)])
        weights = [[0.] * 10 for _ in range(3)]
        update(weights, random.Random(44), 0., 0)
        self.assertEqual(weights[0], [0.] * 10)
        self.assertGreater(weights[1][0], weights[1][5])
        self.assertLess(weights[2][0], weights[2][5])

    def test_average_treats_absent_weights_as_zero(self):
        one = dict(labels=list(LABELS), features="mixed", bias=[0.] * 10, weights={"x": [2.] * 10})
        two = dict(one, weights={}, common={"hi": True})
        mean = average([one, two])
        self.assertEqual(mean["weights"]["x"], [1.] * 10)
        self.assertEqual(mean["common"], two["common"])
        self.assertNotIn("common", one)

    def test_paired_counts_include_regressions_even_when_totals_tie(self):
        rows = [dict(id=i, expected=label, decision=d) for i, (label, d) in enumerate([
            ("purchase", "abstain"), ("purchase", "purchase"), ("hold", "purchase"), ("hold", "other")])]
        after = [dict(r, decision="abstain" if r["decision"] == "purchase" else "purchase") for r in rows]
        self.assertEqual(paired(rows, after), dict(gainedPurchases=1, lostPurchases=1,
                         preventedFalse=1, introducedFalse=1, negativeP=1.0))
        with self.assertRaises(ValueError):
            paired(rows, after[::-1])
        self.assertEqual(exact_p(0, 6), .03125)
        self.assertEqual(exact_p(0, 0), 1)

    def test_single_class_precision_is_unavailable(self):
        for stats in (dict(captured=4, missed=1, false=0, held=0), dict(captured=0, missed=0, false=1, held=3)):
            self.assertIsNone(rates(stats)["precision"])

    def test_external_starter_has_only_the_original_inputs(self):
        old, recent, _, dev = training_sets()
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "starter.zip"
            export(path)
            with zipfile.ZipFile(path) as z:
                self.assertEqual(set(z.namelist()), {"train.csv", "development.csv", "PROMPT.md",
                                                     "CREDITS.csv", "LICENSES.json", "CLINC.md"})
                for name, rows in (("train", old + recent), ("development", dev["original"])):
                    data = list(csv.DictReader(io.StringIO(z.read(name + ".csv").decode())))
                    self.assertCountEqual([(r["text"], r["label"]) for r in data],
                                          [(r.text, r.label) for r in rows])
                    self.assertTrue(all(r["id"] == f"{name[0]}{i:05d}" for i, r in enumerate(data, 1)))
                self.assertNotIn("clinc_test", z.read("CLINC.md").decode())
            with self.assertRaises(FileExistsError):
                export(path)

    def test_original_target_never_counts_any_blind_or_subgroup_rows(self):
        for key in ("v4", "v4b"):
            report = json.loads((RESULTS / f"{key}_evaluation.json").read_text(encoding="utf-8"))
            fixed = report["aggregate"]["oldFixed"]
            for arm, run in fixed.items():
                self.assertEqual(run["total"], 2708)
                for metric in ("false", "captured", "held", "missed", "abstain"):
                    self.assertEqual(run[metric], sum(group[arm][metric] for name, group in report["groups"].items()
                                                      if name not in {"blind", "followup"}))
                if arm != key:
                    delta = report["paired"]["aggregate"]["oldFixed"][arm]
                    self.assertEqual(run["false"] - fixed[key]["false"],
                                     delta["preventedFalse"] - delta["introducedFalse"])
                    self.assertEqual(fixed[key]["captured"] - run["captured"],
                                     delta["gainedPurchases"] - delta["lostPurchases"])
