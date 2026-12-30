import json
import unittest
from types import SimpleNamespace

from V8.verify_archive import verify
import v6b
import v7_data
import v7_model
import v8_data
import v8_evaluate
import v8_model
import v8_rank
import v8_train


class ProtocolTests(unittest.TestCase):
    def test_source_credit_integrity(self):
        verify(v8_data.V8)

    def test_no_partition_collisions(self):
        report = v8_data.audit()
        self.assertEqual(sum(report[k]["rows"] for k in v8_data.TRAIN), 1466)
        self.assertEqual(len(v8_data.development()), 6)
        train = v7_data.training() + v8_data.fresh()
        self.assertEqual(len({r.id for r in train}), len(train))
        for r in train:
            v7_data.check_fields(r.text, r.fields(), r.id)

    def test_training_family_isolation(self):
        pairs = v6b.pairs()
        for a, b in zip(pairs[::2], pairs[1::2], strict=True):
            self.assertEqual(v8_data.fold(a), v8_data.fold(b))
        family = {}
        for r in v7_data.slot_training():
            k = r.id.split("-")[0]
            self.assertEqual(family.setdefault(k, v8_data.fold(r)), v8_data.fold(r))
        self.assertEqual(set(family.values()), set(range(v8_data.FOLDS)))

    def test_selection_penalizes_wrong_payload(self):
        # Both eligible positives emitted, one payload wrong, one real hold.
        cases = {"sample": [(.91, 1, True), (.95, 1, False), (.0, 0, False)]}
        result = v8_train.proposal_trial(cases, {})["bySet"]["sample"]
        self.assertEqual(result["eligible"], 2)
        self.assertEqual(result["captured"], 1)
        self.assertEqual((result["missed"], result["false"]), (1, 1))
        self.assertEqual(result["routingAccuracy"], 2/3)

    def test_paired_improvement_and_regression(self):
        def blank():
            return dict(ready=False, spans=dict.fromkeys(v7_data.FIELDS))

        good = dict(ready=True, spans=dict(item=dict(start=0, end=3), paid=dict(start=4, end=5), bill=None))
        a = v7_data.Example("one", "purchase", "Bus 6", 1, 1, "Bus", "6", "", "clear")
        b = v7_data.Example("two", "quote", "Bus 6 next week", 0, 0, "", "", "", "none")
        out = v8_evaluate.gains([a, b], {"one": blank(), "two": blank()}, {"one": good, "two": good})
        self.assertEqual(out["positive"]["gained"], 1)
        self.assertEqual(out["negative"]["lost"], 1)


class SelectionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.generator = json.loads(v8_rank.SPANS.read_bytes())
        cls.ranker = json.loads(v8_rank.MODEL.read_bytes())

    def scores(self, text):
        return v8_rank.scores(self.ranker, self.generator, text)

    def test_mutually_exclusive_roles(self):
        msg = "🥗 my part was €11,50 of €63 for the picnic"
        rows = self.scores(msg)
        seen = set()
        for candidate, _, _ in rows:
            _, personal, shared = candidate
            if personal and shared:
                self.assertNotEqual(personal, shared)
                seen.add(tuple(msg[i:j] for i, j in (personal, shared)))
        self.assertEqual(seen, {("11,50", "63"), ("63", "11,50")})
        self.assertIn((None, None, None), {c for c, _, _ in rows})

    def test_never_copy_previous_amount(self):
        question = "How much did I spend on coffee?"
        expected = self.scores(question)
        self.scores("They quoted 45 for a repair.")
        self.assertEqual(self.scores(question), expected)
        self.assertTrue(all(c[1:] == (None, None) for c, _, _ in expected))

    def test_joint_can_displace_first_choice(self):
        first, second = ((0, 4), (13, 14), None), ((5, 12), (13, 14), None)
        rows = [(first, 10., 1.), (second, 2., 8.), ((None, None, None), 0., 0.)]
        self.assertEqual(v8_rank.decode(rows, 0.)["item"]["start"], 0)
        out = v8_rank.decode(rows, 1.)
        self.assertEqual(out["item"]["start"], 5)
        self.assertGreaterEqual(out["paid"]["score"], out["item"]["score"])
        self.assertEqual(v7_model.values("Cafe noodles 7", out)["item"], "noodles")

    def test_incomplete_or_shared_cannot_be_eligible(self):
        x = SimpleNamespace(previous=SimpleNamespace(single=True))
        for missing in v7_data.FIELDS:
            spans = dict.fromkeys(v7_data.FIELDS, {"score": 1.})
            if missing != "bill":
                spans[missing] = None
            self.assertEqual(v8_model.eligibility(x, spans, {}), 0.)


if __name__ == "__main__":
    unittest.main()
