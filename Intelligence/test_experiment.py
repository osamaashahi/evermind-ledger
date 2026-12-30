import json
import math
import unittest

from dataset import LABELS, Row, audit, check_disjoint, expand, regression
from model import decision, scores, tokens
from train import MODEL, routing, tokens_key


class IntentExperimentTests(unittest.TestCase):
    def test_no_training_or_validation_text_in_evaluation(self):
        train, validation, tests = audit()
        keys = {tokens_key(r.text) for r in train + validation}
        for r in sum(tests.values(), regression()):
            self.assertFalse(tokens_key(r.text) in keys, r.id)

    def test_split_collision_rejected_even_with_new_id(self):
        with self.assertRaises(ValueError):
            check_disjoint([Row("A", "purchase", "  Paper, 32!")], [Row("B", "quote", "paper 32")])

    def test_distinct_slots_and_reproducible_expansion(self):
        seed = Row("A", "purchase", "{item}|{item}|{amount}|{amount}")
        rows = expand([seed])
        self.assertEqual(rows, expand([seed]))
        for row in rows:
            a, b, c, d = row.text.split("|")
            self.assertNotEqual(a, b)
            self.assertNotEqual(c, d)
        for invalid in ("{bad}", "{item!r}", "{item:>8}", "{{item}}", "{item} {"):
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                expand([Row("B", "purchase", invalid)])

    def test_feature_boundaries_and_money_limitations(self):
        self.assertEqual(tokens("I’VE paid €４,５０ for Cafe\u0301?"), ["i've", "paid", "#", "for", "café", "?"])
        self.assertEqual(tokens("Parking -5"), tokens("Parking 20"))
        self.assertEqual(tokens("Juice 1,250.25"), tokens("Juice 1,50"))

    def test_frozen_scores_are_finite_and_decisions_in_taxonomy(self):
        model = json.loads(MODEL.read_text())
        self.assertEqual(model["labels"], list(LABELS))
        for text in ["", "🧾", "I bought apples today.", "I DIDN’T BUY apples", "delete 10"]:
            vector = scores(model, text)
            self.assertEqual(len(vector), len(LABELS))
            self.assertTrue(all(math.isfinite(x) and 0 <= x <= 1 for x in vector))
            self.assertAlmostEqual(sum(vector), 1.0)
            self.assertIn(decision(vector, model["cutoff"]), (*LABELS, "abstain"))

    def test_abstain_and_false_referrals_are_separate(self):
        rows = [Row("A", "purchase", "item"), Row("B", "quote", "price")]
        vectors = [[0.5, 0.3, 0.2] + [0.0] * 7, [0.9, 0.1] + [0.0] * 8]
        self.assertEqual(decision(vectors[0], 0.6), "abstain")
        self.assertEqual(decision(vectors[1], 0.9), "purchase")
        self.assertEqual(routing(rows, vectors, 0.6),
                         dict(cutoff=0.6, captured=0, missed=1, false=1, held=0))
