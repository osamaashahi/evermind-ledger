import unittest
from collections import Counter

from dataset import Row
from v2_data import distinct, fit_data, load, test_data
from v2_evaluate import compare, share
from v2_train import choose


class IntentV2Tests(unittest.TestCase):
    def test_partitions_and_provenance(self):
        old, new, valid = fit_data()
        groups = test_data()
        self.assertEqual((len(old), len(new), len(valid)), (4860, 1695, 398))
        self.assertEqual({k: len(v) for k, v in groups.items()},
                         {"fresh": 315, "previous": 1020, "regression": 144, "public": 85})
        self.assertEqual(Counter(r.label for r in load("clinc_train")),
                         {"question": 92, "denial": 20, "plan": 13, "other": 31})
        self.assertEqual(Counter(r.label for r in groups["public"]),
                         {"question": 29, "denial": 17, "plan": 11, "other": 28})

    def test_new_data_cannot_repeat_an_amount_normalized_message(self):
        with self.assertRaisesRegex(ValueError, "Normalized overlap"):
            distinct([Row("A", "purchase", "Lemon 3")], [Row("B", "purchase", "lemon 42")])

    def test_precision_constraint_rejects_always_buy_and_empty_sets(self):
        rows = [Row("x", "purchase", "one"), Row("y", "plan", "two")]
        def vector(p):
            return [p, 1 - p] + [0.0] * 8
        self.assertIsNone(choose(rows, [vector(0.9), vector(0.9)]))
        self.assertIsNone(choose(rows, [vector(0.1), vector(0.1)]))
        choice = choose(rows, [vector(0.8), vector(0.6)])
        self.assertEqual(choice["captured"], 1)
        self.assertEqual(choice["false"], 0)
        self.assertEqual(choice["cutoff"], 0.65)

    def test_paired_changes_separate_routing_and_exact_class(self):
        def model(purchase):
            bias = ([10, 0] if purchase else [0, 10]) + [0] * 8
            return dict(bias=bias, features="mixed", weights={}, cutoff=0.6)
        models = {"v1": model(True), "v2": model(False)}
        rows = [Row("x", "purchase", "cab"), Row("y", "question", "fare?")]
        report, _ = compare(models, rows)
        self.assertEqual(report["changes"]["holds"]["corrected"], ["y"])
        self.assertEqual(report["changes"]["purchases"]["regressed"], ["x"])
        self.assertEqual(report["v2"]["accuracy"], 0.5)
        self.assertIsNone(report["v2"]["precision"])
        self.assertIsNone(share(0, 0))
