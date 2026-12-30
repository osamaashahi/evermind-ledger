"""Synthetic test cases and V12 experiment boundaries."""
from dataclasses import replace
import json
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from test_v9_guard import ORDINARY, UNSAFE
from v7_data import Example
from v7_spans import tokenize
import v11_data
from v11_network import GLOBAL, LOCAL
from v12_candidates import make, supported, LIMIT
from v12_model import Candidate, choose
import v12_oof as oof
import v12_verify as verify


def blank(text):
    return [0.]*(GLOBAL+LOCAL*len(tokenize(text)))


class ProposalTests(unittest.TestCase):
    def test_safely_expand_notation(self):
        for text in (*ORDINARY, "Apple - 39", "Coat – £42", "Soup — $12.10", "49 - flowers"):
            self.assertTrue(supported(text), text)
        for text in (*UNSAFE, "Shoe -15", "Shoe -$15", "Oil - 5k", "- 33 socks", "bag − 9",
                     "5 - 3 tea", "tea - 10%", "tea - -4", "cake - 1,23,4", "Tea ‎- 9"):
            self.assertFalse(supported(text), text)

    def test_price_is_grounded_and_excluded_from_items(self):
        text = "Spent 1,500 on the new coat"
        s = make(text, blank(text))
        self.assertGreater(len(s.alternatives), 5)
        for pair in s.alternatives:
            self.assertEqual(text[slice(*pair.paid)], "1,500")
            self.assertNotIn("1,500", text[slice(*pair.item)])

    def test_bound_and_qualifier(self):
        text = "Spent 8 on the juice (large)"
        s = make(text, blank(text))
        self.assertIn("juice (large)", [text[slice(*c.item)] for c in s.alternatives])
        long = "I paid 12 for " + "sample "*80
        self.assertEqual(len(make(long, blank(long)).alternatives), LIMIT)

    def test_cannot_supply_another_messages_amount(self):
        for text in ("Did I spend anything on coffee?", "breakfast", "4 coffees for 12", "sale 40%"):
            self.assertIsNone(make(text, blank(text)))

    def test_acceptance_mass_is_shared(self):
        score = verify.score(dict(gate={}, rank={"right": 2.}), {}, [{}, {"right": 1.}])
        self.assertAlmostEqual(sum(score), .5)
        self.assertGreater(score[1], score[0])

    def test_weights_can_rerank(self):
        x = SimpleNamespace(candidates=[Candidate((0, 3), (9, 10), .6, .0, {"full": .04}),
                                        Candidate((0, 8), (9, 10), .4, .0, {"full": .7})])
        cfg = dict(prior=0., weight=0., checker="full")
        self.assertEqual(choose(x, cfg)[1]["item"]["end"], 3)
        self.assertEqual(choose(x, dict(cfg, weight=.7))[1]["item"]["end"], 8)

    def test_hard_negatives_are_model_predictions(self):
        text = "green tea 7"
        z = blank(text)
        z[11] = z[34] = 12.
        z[GLOBAL+LOCAL] = 12.
        r = Example("a", "purchase", text, 1, 1, "green tea", "7", "", "clear")
        b = Example("b", "quote", text, 0, 0, "", "", "", "none")
        unknown = replace(r, id="c", ready=None)
        with patch.object(verify, "annotations", return_value={}):
            samples = list(verify.samples([(r, z), (b, z), (unknown, z)]))
        self.assertEqual([s.outcome for s in samples], ["wrongItem", "false"])
        self.assertEqual(samples[1].target, -1)
        self.assertGreater(samples[0].target, 0)


class FoldTests(unittest.TestCase):
    def test_transitive_partition(self):
        rows = [SimpleNamespace(id=k, text=t) for k, t in
                (("A-1", "two cases"), ("A-2", "pot 75"), ("B", "pot 6"),
                 ("V6Y0100c", "tea 5"), ("V6Y0100i", "a tea"), ("V10S0003", "one"), ("V10S0017", "two"))]
        f = oof.partition(rows)
        self.assertEqual(f["A-1"], f["B"])
        self.assertEqual(f["V6Y0100c"], f["V6Y0100i"])
        self.assertEqual(f["V10S0003"], f["V10S0017"])

    def test_all_scores_are_out_of_fold(self):
        rows = v11_data.training()
        folds = oof.partition(rows)
        manifest = json.loads((oof.V12/"folds.json").read_bytes())
        self.assertEqual(oof.digest(oof.packed(folds).encode()), manifest["assignment"])
        seen = set()
        for i in range(oof.FOLDS):
            train, held = oof.split(rows, folds, i)
            ids = {r.id for r in held}
            self.assertTrue(ids.isdisjoint(r.id for r in train))
            self.assertTrue(ids.isdisjoint(seen))
            seen.update(ids)
            self.assertEqual(manifest["folds"][i]["held"], len(held))
            self.assertEqual(manifest["folds"][i]["train"], len(train))
        self.assertEqual(seen, set(folds))


class PublicPartitionTests(unittest.TestCase):
    def test_credits_and_partitions(self):
        import v12_data as data
        by_split = data.audit()
        self.assertEqual([by_split[k]["messages"] for k in ("train", "dev", "public")], [73, 24, 35])
        self.assertEqual(sum(g["ready"] for g in by_split.values()), 52)

    def test_recipe_arms(self):
        recipes = json.loads((oof.V12 / "recipe.json").read_bytes())
        control = recipes["control12"]["ready"]
        self.assertEqual(dict(control, checker="full"), recipes["verified12"]["ready"])
        base = json.loads((v11_data.V11 / "recipe.json").read_bytes())["hybrid11"]
        for name, config in recipes.items():
            for key in ("intent", "fields", "event"):
                self.assertEqual(config[key], base[key])
            self.assertGreater(config["ready"]["cutoff"], 0)
