"""V10 training boundaries, synthetic decoding cases and projection invariants."""
import json
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from v7_data import Example, FIELDS, NUM
from v7_model import values
from v7_spans import tokenize
import v9_data
import v10_augment
import v10_data as data
import v10_model as model
import v10_network as network
import v10_roles as roles


def feature(index, column):
    return 32 + 13*index + column


def decode(text, logits):
    predictions, options = model.decode(tokenize(text), logits, dict.fromkeys(FIELDS))
    return SimpleNamespace(roles=predictions, options=options)


def spans(x, role=1.):
    return model.fields(x, dict(item=0., amount=0., role=role))


class TrainingTests(unittest.TestCase):
    def test_control_contains_only_previous_training_and_contrasts(self):
        corpus, labels = v10_augment.generate()
        self.assertEqual(corpus, (data.V10 / "contrasts.csv").read_text())
        self.assertEqual(labels, (data.V10 / "contrasts_roles.csv").read_text())
        baseline, treatment = data.training(False), data.training(True)
        self.assertEqual(baseline, v9_data.training() + data.load("contrasts"))
        self.assertEqual(treatment, baseline + data.load("train"))
        self.assertEqual(len(treatment), len({r.id for r in treatment}))
        for extra, rows in ((False, baseline), (True, treatment)):
            self.assertEqual(network.vocab(rows), json.loads(network.vocab_path(extra).read_bytes()))

    def test_partition_and_credit_integrity(self):
        stats = data.audit()
        self.assertEqual({k: v["rows"] for k, v in stats.items()},
                         {"contrasts": 1628, "blind": 411, "train": 658, "dev": 113, "public": 207})

    def test_role_positions_and_invalid_annotations(self):
        row = Example("case", "purchase", "Orbit 4, paid 40 of 80", 1, 0, "Orbit 4", "40", "80", "share")
        tokens = tokenize(row.text)
        with patch.object(data, "load", return_value=[row]):
            for tag in ("identifier paid bill", "identifier bill paid", "paid paid bill",
                        "identifier paid", "identifier paid invalid"):
                with self.subTest(tag=tag), patch.object(data, "read_csv", return_value=[dict(id="case", roles=tag)]):
                    if tag != "identifier paid bill":
                        with self.assertRaises(ValueError):
                            data.roles("train")
                    else:
                        tags = network.role_targets(row, tokens, row, data.roles("train"))
                        self.assertEqual([data.ROLES[i] for i in tags if i >= 0], tag.split())
        self.assertEqual(network.targets(row, tokens, row)[4:8], [0, 1, 4, 6])

    def test_legacy_ambiguous_price_has_no_forced_role(self):
        row = Example("case", "purchase", "2 wraps for 2", 1, 0, "wraps", "2", "", "mixed")
        tokens = tokenize(row.text)
        self.assertEqual(network.role_targets(row, tokens, row, {}), [-1]*len(tokens))
        self.assertEqual(network.targets(row, tokens, row)[6], -2)
        # New position-specific tags can disambiguate the two identical literals.
        tags = network.role_targets(row, tokens, row, {"case": ["quantity", "paid"]})
        self.assertEqual(tags, [data.ROLES.index("quantity"), -1, -1, data.ROLES.index("paid")])

    def test_gradient_and_context_isolation(self):
        quote = SimpleNamespace(id="q", text="They quoted 45 for a repair.")
        question = SimpleNamespace(id="ask", text="How much did I spend on coffee?")
        purchase = SimpleNamespace(id="p", text="The café charged 6.30 for tea.")
        with tempfile.TemporaryDirectory() as tmp:
            binary = Path(tmp) / "net"
            network.compile_net(binary)  # Also runs finite differences on all six parameter blocks.
            for extra in (False, True):
                alone = network.predict(binary, [question], extra)
                for batch in ([quote, question, purchase], [purchase, question, quote]):
                    result = network.predict(binary, batch, extra)
                    self.assertEqual(result[question.id], alone[question.id])
                    x = decode(question.text, result[question.id])
                    self.assertFalse(x.roles)
                    self.assertIsNone(spans(x)["paid"])
                    self.assertIsNone(spans(x)["bill"])


class DecodingTests(unittest.TestCase):
    def test_role_evidence_and_item_exclusion(self):
        text = "Orbit 4 cost 120 after 7 days"
        z = [0.]*(32+13*len(tokenize(text)))
        z[feature(0, 0)] = 10.
        # Force the strongest item candidate to contain the price.
        z[feature(3, 1)] = 12.
        z[feature(1, 1)] = 11.
        z[23] = 12.
        for i, score, label in [(1, 9., "identifier"), (3, 8., "paid"), (5, 10., "time")]:
            z[feature(i, 3)] = score
            z[feature(i, 5+data.ROLES.index(label))] = 15.
        x = decode(text, z)
        self.assertEqual(values(text, spans(x, role=0.))["paid"], "7")
        self.assertEqual(values(text, spans(x)), dict(item="Orbit 4", paid="120", bill=""))
        for p in x.roles.values():
            self.assertAlmostEqual(sum(p.values()), 1.)

    def test_no_amount_can_be_both_personal_and_total(self):
        text = "☕ 4.25 of 19.00 brunch"
        z = [0.]*(32+13*len(tokenize(text)))
        z[feature(1, 3)], z[feature(1, 4)] = 11., 10.
        z[feature(3, 4)] = 9.
        z[feature(4, 0)] = z[feature(4, 1)] = 8.
        self.assertEqual(values(text, spans(decode(text, z))),
                         dict(item="brunch", paid="4.25", bill="19.00"))

    def test_bare_number_cannot_be_item_or_cross_currency(self):
        text = "42 café €6"
        tokens = tokenize(text)
        z = [0.]*(32+13*len(tokens))
        items = {text[slice(*s)] for k, s, _ in model.candidates(tokens, z) if k == "item" and s}
        self.assertEqual(items, {"42 café", "café"})

    def test_legacy_projection_scores_only_final_spans(self):
        row = SimpleNamespace(id="a", text="Orbit 4 for 4 of 12 in 3 days", paid="4", bill="12")
        intervals = [m.span() for m in NUM.finditer(row.text)]
        self.assertEqual(list(roles.positions([row], {})),
                         [("a", intervals[2], "bill"), ("a", intervals[3], "other")])
        reference = {"a": ["identifier", "paid", "bill", "time"]}

        def layer(index):
            return {"a": {"spans": {"item": None, "paid": dict(zip(("start", "end"), intervals[index])),
                                      "bill": dict(zip(("start", "end"), intervals[2]))}}}

        outputs = {"left": layer(0), "right": layer(1)}
        results = roles.evaluate("legacy", [row], outputs, {}, outputs, reference)
        self.assertNotIn("eight", results)
        self.assertEqual(results["three"]["right"]["macroF1"], 1.)
        self.assertEqual(results["three"]["left"]["accuracy"], .5)
        self.assertEqual(results["three"]["left"]["confusion"]["other"]["paid"], 1)
        self.assertEqual(results["three"]["left"]["confusion"]["paid"]["other"], 1)
