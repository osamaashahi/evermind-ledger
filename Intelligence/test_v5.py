import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from dataset import LABELS
from train import RESULTS
from v5_base import CONTROL, reviewed
from v5_data import audit, specialist_pairs
from v5_evaluate import REPORT, SNAPSHOT, datasets, digest, independent, unique_rows, wilson
from v5_specialist import EXPANDED, INDICES, TARGETS, tokenize
from v5_train import RECIPE, combine, pool, rank


class V5Training(unittest.TestCase):
    def test_new_messages_are_disjoint(self):
        self.assertEqual(audit()["supplement"], 3092)
        for expanded, size in ((False, 1624), (True, 3092)):
            pairs = specialist_pairs(expanded)
            self.assertEqual(len(pairs), size)
            self.assertEqual(sum(r.label in TARGETS for r in pairs), size-80)

    def test_specialist_masks_currency_and_amount_shape(self):
        self.assertEqual(tokenize("Café ¥８,２００"), tokenize("Café ₺1.20"))
        self.assertEqual(tokenize("Jo’s １／２"), tokenize("Jo's 1/2"))
        self.assertNotEqual(tokenize("2 for 6"), tokenize("2 for six"))

    def test_unreviewed_code_is_rejected_before_copy(self):
        with TemporaryDirectory() as d:
            folder = Path(d)
            (folder / "train.py").write_text("pass", encoding="utf-8")
            with self.assertRaises(ValueError):
                reviewed(folder, "train.py", folder / "absent")

    def test_specialist_only_moves_mass_to_one_competitor(self):
        base = [.55] + [.05]*9
        specialist = [.1, .1, .5, .2, .1]
        config = json.loads(RECIPE.read_text())
        combined = combine(base, base, None, specialist, config)
        self.assertAlmostEqual(sum(combined), 1)
        self.assertAlmostEqual(combined[0], .11)
        self.assertAlmostEqual(combined[INDICES[2]], .49)
        for i in range(1, 10):
            if i != INDICES[2]:
                self.assertAlmostEqual(combined[i], .05)
        self.assertEqual(base[0], .55)
        for method in ("log", "linear"):
            self.assertEqual(pool(base, [], 0, method), base)
            self.assertEqual(pool([], base, 1, method), base)
            self.assertAlmostEqual(sum(pool([1., 0.], [0., 1.], .75, method)), 1.)

    def test_per_set_floor_beats_lower_false_total(self):
        a = dict(a=dict(captured=3, false=2), b=dict(captured=1, false=1))
        b = dict(a=dict(captured=4, false=0), b=dict(captured=0, false=0))
        floors = dict(a=3, b=1)
        self.assertLess(rank(a, floors, 4), rank(b, floors, 6))
        selection = json.loads((RESULTS / "v5_validation.json").read_bytes())
        self.assertEqual(len(selection["trials"]), 108)
        self.assertEqual(selection["selected"]["shortfall"], 0)
        self.assertEqual(dict(selection["selected"]["config"], labels=list(LABELS)),
                         json.loads(RECIPE.read_bytes()))


class V5Report(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.report = json.loads(REPORT.read_bytes())

    def test_sets_and_predictions(self):
        sections, frozen = datasets()
        self.assertEqual(len(frozen), 4090)
        rows = unique_rows(sections)
        self.assertEqual(len(rows), 4979)
        for v in independent(rows, frozen, None, True):
            self.assertEqual(len(v), len(rows))
        for name, size in (("oldFixed", 2708), ("priorIntents", 1991), ("priorAll", 3364)):
            self.assertEqual(len(sections["aggregate"][name]), size)
        for path, key in ((SNAPSHOT, "scores"), (RECIPE, "recipe"), (CONTROL, "retrained"),
                          (EXPANDED, "specialist")):
            self.assertEqual(digest(path), self.report[key+"Sha256"])

    def test_paired_counts_and_comparable_results(self):
        for section in ("groups", "development", "subgroups", "aggregate"):
            for name, table in self.report[section].items():
                self.assertEqual(len(table), 9)
                new = table["v5"]
                for arm, changes in self.report["paired"][section][name].items():
                    prior = (table | self.report["controls"][section][name])[arm]
                    self.assertEqual(new["captured"] - prior["captured"],
                                     changes["gainedPurchases"] - changes["lostPurchases"])
                    self.assertEqual(new["false"] - prior["false"],
                                     changes["introducedFalse"] - changes["preventedFalse"])
                    self.assertEqual(sum(prior["missedByTop"].values()), prior["missed"])
        self.assertNotIn("accuracy", self.report["aggregate"]["oldFixed"]["v5"])
        self.assertIsNone(self.report["groups"]["heldout"]["v5"]["precision"])
        self.assertIsNone(self.report["groups"]["banking"]["v5"]["recall"])

    def test_blind_and_historical_targets_are_distinct(self):
        goals = self.report["targets"]
        self.assertFalse(goals["oldFixed"]["met"])
        self.assertEqual(goals["unseen"]["atLeast98"], dict(precision=True, recall=False,
                                                            routingAccuracy=False, accuracy=False))
        self.assertIsNone(wilson(0, 0))
        self.assertLess(wilson(157, 160)[0], .98)


if __name__ == "__main__":
    unittest.main()
