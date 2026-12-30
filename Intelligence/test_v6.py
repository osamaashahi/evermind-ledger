import json
import unittest
from collections import Counter

from dataset import LABELS
from model import decision
from v6_data import audit, family, training
from v6_evaluate import REPORT, goals
from v6_model import RECIPE, features, single_number
from v6_train import ARMS, Output, blend, classify, metrics, rank, select_cutoff


class SeparateDecisions(unittest.TestCase):
    def test_annotations_and_missing_values(self):
        rows = training()
        self.assertEqual(len(rows), 16620)
        self.assertEqual(Counter((r.event, r.ready) for r in rows),
                         {(0, 0): 7601, (1, None): 4950, (1, 0): 2194, (1, 1): 1875})
        by_family = {}
        for row in rows:
            self.assertEqual(by_family.setdefault(family(row), (row.event, row.ready)),
                             (row.event, row.ready))
            if row.label == "clarify":
                self.assertEqual(row.ready, 0)
            if row.ready:
                self.assertTrue(row.event)

    def test_separation_from_earlier_splits(self):
        splits = audit()
        self.assertEqual((splits["blind"]["rows"], splits["dev"]["rows"]), (437, 344))
        self.assertEqual(sum(s["rows"] for k, s in splits.items() if k not in ("blind", "dev")), 1196)

    def test_amount_shape_requires_separate_verification(self):
        for phrase in ("Grapes 1,234.50", "Café ₪12", "Taxi １０", "Coffee 4,70"):
            self.assertTrue(single_number(phrase))
        for phrase in ("Coffee", "Tickets 25 and parking 3", "123", "Tea -4", "Tea ½",
                       "Rate 12/hour", "Discount 8%", "Paid 14 at 1:30"):
            self.assertFalse(single_number(phrase))
        self.assertEqual(features("Cider €5,100", {}), features("Cider ₦１４.００", {}))

    def test_event_survives_missing_details(self):
        scores = [.08] + [.01]*7 + [.84, .01]
        recipe = dict(intent=dict(weights=[1.], method="linear", cutoff=.6),
                      event=dict(context=.25, clarify=1., cutoff=.6), ready=dict(context=.25, cutoff=.5))
        vector, layer = classify(Output([scores], .95, .96, False), recipe)
        self.assertTrue(layer["event"])
        self.assertFalse(layer["ready"])
        self.assertEqual(decision(vector, .6), "clarify")
        _, layer = classify(Output([scores], .08, .96, True), recipe)
        self.assertFalse(layer["event"])
        self.assertFalse(layer["ready"])
        self.assertEqual(layer["readyScore"], 0)

    def test_weighted_scores_and_boundary(self):
        for method in ("linear", "log"):
            result = blend([[1, 0]+[0]*8, [0, 1]+[0]*8], dict(weights=[.5, .5], method=method))
            self.assertAlmostEqual(sum(result), 1.)
            self.assertEqual(result[0], result[1])
        trial = select_cutoff({}, {"dev": ([(1, .70), (0, .69), (1, .95)], None)})
        self.assertEqual(trial["config"]["cutoff"], .70)
        self.assertEqual(trial["bySet"]["dev"]["recall"], 1.)

    def test_selection_costs_and_undefined_tasks(self):
        self.assertLess(rank([metrics(90, 8, 100, 200)]), rank([metrics(79, 0, 100, 200)]))
        self.assertEqual(metrics(0, 0, 100, 200)["recall"], 0.)
        self.assertEqual(goals({"recall": .981, "accuracy": .95, "precision": None}),
                         {"recall": True, "accuracy": False})


class FrozenV6(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.report = json.loads(REPORT.read_bytes())

    def test_recipe_matches_selection_and_replay(self):
        from v6_train import REPORT as selection
        recipe = json.loads(RECIPE.read_bytes())
        trials = json.loads(selection.read_bytes())
        self.assertEqual(recipe["components"], list(ARMS))
        self.assertEqual(recipe["labels"], list(LABELS))
        self.assertEqual(len(trials["intent"]), 135)
        for task in ("intent", "event", "ready"):
            self.assertEqual(trials[task][0]["config"], recipe[task])
            self.assertEqual(min(t["rank"] for t in trials[task]), trials[task][0]["rank"])
            for group, data in trials[task][0]["bySet"].items():
                actual = (self.report["development"][group]["v6"] if task == "intent"
                          else self.report["layers"][group][task])
                for k in ("captured", "false", "missed", "held"):
                    self.assertEqual(actual[k], data[k])

    def test_view_counts_and_disagreement(self):
        self.assertEqual(len(self.report["groups"]), 14)
        self.assertEqual(self.report["aggregate"]["priorV6"]["v6"]["total"], 3841)
        for group in self.report["groups"].values():
            self.assertEqual(len(group), 10)
        for name, stats in self.report["earlierReviews"].items():
            self.assertEqual(len(stats["raters"]), 2)
            for rater in stats["raters"]:
                for k in ("event", "ready"):
                    self.assertEqual(rater[k]["total"], stats["total"])
                self.assertLessEqual(rater["missedReadyAtEvent"], rater["ready"]["missed"])
            if name == "all":
                self.assertEqual(stats["total"], 1277)
