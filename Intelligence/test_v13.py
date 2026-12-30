"""Synthetic checks of the V13 decision, gradients, vocabulary and fold handling."""
from collections import Counter
from math import log
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from v7_data import Example
from v7_spans import tokenize
from v11_network import GLOBAL, LOCAL
from v12_candidates import make
from v13_fit import Sample, encode, examples, fit, residuals
from v13_joint import distribution, features, posterior
from v13_model import Pair, choose, classify


class JointChoiceTests(unittest.TestCase):
    def test_derivatives_match_loss_for_hold_and_every_choice(self):
        point = [-.23, .5, -.4, 1.2]
        for y in range(len(point)):
            def loss(parameters):
                return -log(distribution(parameters[0], parameters[1:])[y])
            shared, ranks = residuals(distribution(point[0], point[1:]), y)
            for i, analytic in enumerate([shared]+ranks):
                a, b = point.copy(), point.copy()
                a[i] += 1e-5
                b[i] -= 1e-5
                self.assertAlmostEqual((loss(a)-loss(b))/2e-5, analytic, places=7)

    def test_hold_can_win_and_evidence_shifts_all_pairs(self):
        a = distribution(-10, [1., 2.])
        b = distribution(10, [1., 2.])
        self.assertGreater(a[0], .99)
        self.assertGreater(b[2], b[0])
        self.assertAlmostEqual(a[1]/a[2], b[1]/b[2])
        self.assertEqual(distribution(23., []), [1.])
        self.assertAlmostEqual(sum(distribution(8000., [100., 200.])), 1.)

    def test_one_message_cannot_create_its_own_vocabulary(self):
        sample = Sample(0, 1., {"unique": 1.}, [{"rare": 2.}]*32)
        gate, spans, _ = encode([sample])
        self.assertEqual((gate, spans), ({}, {}))

    def test_joint_training_learns_both_tasks(self):
        choices = [{"first": 1.}, {"second": 1.}]
        a, b = {"complete": 1.}, {"uncertain": 1.}
        model = fit([Sample(2, 1., a, choices), Sample(0, 1., b, choices)]*8)
        self.assertGreater(posterior(model, (a, choices))[2], .5)
        self.assertGreater(posterior(model, (b, choices))[0], .5)

    def test_unrepresented_purchases_are_never_negative_training_cases(self):
        text = "light bulbs 25"
        zero = [0.]*(GLOBAL+LOCAL*len(tokenize(text)))
        missing = Example("test", "purchase", text, 1, 1, "other", "25", "", "clear")
        stats = Counter()
        self.assertEqual(list(examples([(missing, zero)], {}, stats)), [])
        self.assertEqual(stats["unresolvedPositive"], 1)

    def test_scorer_is_invariant_to_supported_prices_and_symbols(self):
        def extract(text):
            z = [0.]*(GLOBAL+LOCAL*len(tokenize(text)))
            return features(make(text, z), z)
        self.assertEqual(extract("Lunch $23"), extract("Lunch €6.50"))

    def test_no_previous_price_or_unsupported_amount(self):
        for text in ("How much did lunch cost?", "Bought 2 snacks for 12", "coffee -3"):
            self.assertIsNone(make(text, [0.]*(GLOBAL+LOCAL*len(tokenize(text)))))

    def test_ranker_can_reverse_a_legacy_selection(self):
        x = SimpleNamespace(candidates=[
            Pair((0, 3), (8, 9), .8, {"full": .1}),
            Pair((0, 7), (8, 9), .2, {"full": .9})])
        cfg = dict(model="full", weight=.7, evidence=.5)
        value, output = choose(x, cfg, .4)
        self.assertEqual(output["item"]["end"], 7)
        self.assertAlmostEqual(value, .69*.7)
        self.assertAlmostEqual(choose(x, dict(cfg, weight=0.), 1.)[0], .8)

    @patch("v13_model.intent", return_value=[1.])
    def test_override_can_promote_an_event_without_changing_original_confidence(self, _):
        x = SimpleNamespace(event=.1, reported=.1, candidates=[Pair((0, 3), (4, 5), .8, {"full": .9})])
        cfg = dict(model="full", weight=.5, evidence=.3, cutoff=.5, gated=False)
        recipe = dict(intent={}, ready=cfg, event={"prior": .7, "cutoff": .62})
        _, out = classify(x, recipe)
        self.assertTrue(out["event"] and out["ready"])
        self.assertAlmostEqual(out["originalEventScore"], .1)
        self.assertEqual(out["eventScore"], .62)
        _, gated = classify(x, dict(recipe, ready=dict(cfg, gated=True)))
        self.assertFalse(gated["event"] or gated["ready"])
        self.assertFalse(any(gated["spans"].values()))
        x.candidates = []
        self.assertFalse(classify(x, recipe)[1]["ready"])


class ReviewTests(unittest.TestCase):
    def test_character_offsets_and_duplicate_answers(self):
        from v13_review import judgments
        data = {"id": "x", "choice": "purchase", "item": [2, 5], "paid": [6, 8]}
        sample = {"x": SimpleNamespace(text="🍵 tea 12")}
        export = dict(version=13, offsets="Unicode code points, end exclusive", answers=[data])
        self.assertEqual(judgments(export, sample)["x"], dict(item="tea", paid="12", bill=""))
        for bad in (dict(data, paid=[6, 7]), dict(data, item=[2, 8]), dict(data, choice="yes")):
            with self.assertRaises(ValueError):
                judgments(dict(export, answers=[bad]), sample)
        with self.assertRaises(ValueError):
            judgments(dict(export, answers=[data, data]), sample)

    def test_conflicting_or_uncertain_judgments_do_not_count_as_holds(self):
        from v13_review import compare, NATIVE
        x = dict(a=None, b=None, c="unsure")
        y = dict(a=None, b={"item": "coffee"}, c="unsure")
        report = compare([x, y], dict.fromkeys(x), {"a": {arm+"_ready": "0" for arm in NATIVE}})
        self.assertEqual(report["unresolved"], ["b", "c"])
        self.assertEqual(report["proposals"]["hybrid13"]["held"], 1)
