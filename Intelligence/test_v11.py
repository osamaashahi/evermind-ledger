"""V11 synthetic, partition and decision invariants."""
from types import SimpleNamespace
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from v7_data import Example
from v7_spans import tokenize
from v9_guard import safe_amount
import v11_data as data
import v11_evaluate as evaluation
import v11_model as model
import v11_network as net
import v11_verify as verify


def blank(text):
    return [0.]*(net.GLOBAL+net.LOCAL*len(tokenize(text)))


def features(i, k):
    return net.GLOBAL+net.LOCAL*i+k


def raw_example(text="red tea 7"):
    return Example("fixture", "purchase", text, 1, 1, "red tea", "7", "", "clear")


def config(**changes):
    return dict(dict(aux=0., checker=0., prior=0., cutoff=.5), **changes)


class JointTransactionTests(unittest.TestCase):
    def test_joint_normalizes_across_holds_and_every_pair(self):
        r = raw_example()
        none, review, pairs = model.joint(tokenize(r.text), blank(r.text))
        self.assertEqual(set(pairs), {(0, 0), (0, 1), (1, 1)})
        self.assertAlmostEqual(none+review+sum(pairs.values()), 1.)
        self.assertAlmostEqual(none, .2)
        self.assertAlmostEqual(review, .2)

    def test_compatibility_conditions_item_on_price(self):
        text = "red tea 7"
        z = blank(text)
        z[features(0, 13)] = 2.
        z[features(1, 17)] = 2.
        z[features(2, 21)] = 3.
        _, _, ps = model.joint(tokenize(text), z)
        self.assertEqual(max(ps, key=ps.get), (0, 1))
        z[features(2, 21)] = 0.
        self.assertEqual(len(set(model.joint(tokenize(text), z)[2].values())), 1)

    def test_pointer_projection_after_joint_head(self):
        z = blank("abc 7")
        z[features(1, 11)] = 4.
        z[features(0, 14)] = 19.
        compact = model.compact(z)
        self.assertEqual(len(compact), 32+13*2)
        self.assertEqual(compact[-2], 4.)
        self.assertEqual(sum(compact), 4.)

    def test_price_cannot_be_part_of_item(self):
        tokens = tokenize("bag 7 now")
        self.assertEqual(list(verify.intervals(tokens)), [(0, 0), (2, 2)])
        for text in ("tea 5 and 4", "tea -7", "tea 15%", "tea 3/4", "tea 1..2", "tea 1,500, 2"):
            x = SimpleNamespace(single=safe_amount(text), candidates=[])
            model.alternatives(x, tokenize(text), blank(text), None, {}, None)
            self.assertEqual(model.choose(x, config()), (0., None))
        self.assertTrue(safe_amount("tea 1,500"))

    def test_candidate_verification_is_payload_specific(self):
        x = SimpleNamespace(candidates=[
            model.Candidate((0, 3), (8, 9), .51, .3, .05, 0.),
            model.Candidate((0, 7), (8, 9), .42, .3, .95, 0.)])
        self.assertEqual(model.choose(x, config())[1]["item"]["end"], 3)
        self.assertEqual(model.choose(x, config(checker=.4))[1]["item"]["end"], 7)
        a = verify.features(["red", "tea", "#num"], 0, 0)
        b = verify.features(["red", "tea", "#num"], 0, 1)
        self.assertNotEqual(a, b)

    def test_verification_uses_ineligible_and_corrupted_negatives(self):
        r = raw_example()
        other = Example("question", "question", "tea 7?", 0, 0, "", "", "", "none")
        unknown = SimpleNamespace(ready=None, text="green tea 7")
        with patch.object(verify, "annotations", return_value={}):
            samples = list(verify.examples([r, other, unknown]))
        self.assertCountEqual([label for _, label, _ in samples],
                              ["correct", "wrongItem", "wrongItem", "ineligible"])
        self.assertTrue(all(w > 0 for _, _, w in samples))

    def test_features_do_not_expose_specific_currency_or_price(self):
        def vector(text):
            return verify.features([w for w, _, _ in tokenize(text)], 0, 0)
        self.assertEqual(vector("tea €7"), vector("tea ¥1,500"))
        self.assertEqual(vector("tea £78.50"), vector("tea $110"))

    def test_funnel_identifies_first_failed_stage(self):
        r = raw_example()
        x = SimpleNamespace(single=True, event=.8, reported=.1,
                            candidates=[model.Candidate((0, 7), (8, 9), .9, .0, .0, .0)])
        recipe = dict(event=dict(prior=0., cutoff=.7), ready=config())

        def outcome(key):
            cell = evaluation.funnel([r], {r.id: x}, recipe)
            self.assertEqual(cell[key], 1)
            self.assertEqual(sum(cell.values()), 2)

        outcome("exact")
        recipe["ready"]["cutoff"] = .95
        outcome("belowCutoff")
        x.event = .2
        outcome("eventMiss")
        x.candidates.clear()
        outcome("absentFromShortlist")
        x.single = False
        outcome("unsafe")

    def test_fit_reads_training_only(self):
        orig = data.load
        with patch.object(data, "load", side_effect=lambda split: orig(split) if split == "train"
                          else self.fail("Fit requested non-training split")):
            xs = data.training()
        self.assertEqual(len(xs), 25102)
        self.assertEqual(sum(r.id.startswith("V11") for r in xs), 454)
        self.assertEqual(len({r.id for r in xs}), len(xs))

    def test_splits_and_attribution(self):
        stats = data.audit()
        self.assertEqual(sum(cell["rows"] for cell in stats.values()), 711)
        self.assertEqual(stats["publicV11P"]["rows"], 124)
        self.assertEqual(stats["publicV11D"]["rows"], 22)

    def test_trained_models_isolate_messages(self):
        # A price in the previous quote must never appear in a price-free question.
        question = SimpleNamespace(id="q", text="How much did I spend on coffee?")
        quote = SimpleNamespace(id="prior", text="They quoted 45 for a repair.")
        with tempfile.TemporaryDirectory() as tmp:
            binary = Path(tmp) / "net"
            net.compile_net(binary)
            for extra in (False, True):
                both = net.predict(binary, [quote, question], extra)
                alone = net.predict(binary, [question], extra)
                self.assertEqual(alone[question.id], both[question.id])
                tokens = tokenize(question.text)
                roles, fields = model.ten.decode(tokens, model.compact(alone[question.id]),
                                                 dict.fromkeys(("item", "paid", "bill")))
                self.assertEqual(roles, {})
                self.assertEqual([s for s, _, _ in fields["paid"]], [None])
                self.assertFalse(safe_amount(question.text))

    def test_unavailable_labels_never_leak_to_prediction(self):
        text = "red tea 7"
        rows = [raw_example(text), Example("other", "denial", text, 0, 0, "", "", "", "none")]
        mapping = net.vocab(rows)
        self.assertEqual(net.encode([rows[0]], mapping), net.encode([rows[1]], mapping))


if __name__ == "__main__":
    unittest.main()
