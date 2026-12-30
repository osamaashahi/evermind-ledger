"""Protocol, gradient, extraction and message isolation checks for the V9 experiment."""
import json
from pathlib import Path
from types import SimpleNamespace
import tempfile
import unittest

from v7_data import FIELDS
from v7_model import values
from v7_spans import tokenize
import v9_augment
import v9_data
import v9_model
import v9_network


def proposed(text, logits):
    options = v9_model.options(text, logits, dict.fromkeys(FIELDS))
    return v9_model.fields(SimpleNamespace(options=options), dict(item=0., amount=0.))


class NeuralTests(unittest.TestCase):
    def test_data_boundaries(self):
        self.assertEqual(v9_augment.generate(), (v9_data.V9 / "contrasts.csv").read_text())
        report = v9_data.audit()
        self.assertEqual(report["public"], dict(rows=239, events=142, ready=30))
        control, full = v9_data.training(False), v9_data.training()
        self.assertEqual(control + v9_data.load("train"), full)
        self.assertEqual(len(control), 21605)
        self.assertEqual(len(full), 22362)
        self.assertEqual(v9_network.vocab(control), json.loads(v9_network.vocab_path(False).read_text()))
        self.assertEqual(v9_network.vocab(full), json.loads(v9_network.vocab_path(True).read_text()))

    def test_field_competition(self):
        text = "Coffee 1,200.50 350"
        z = [0.]*39
        z[32], z[33], z[37], z[38] = 9., 11., 8., -10.
        self.assertEqual(values(text, proposed(text, z)), dict(item="", paid="350", bill="1,200.50"))
        z[21], z[22], z[23] = 70., 70., 70.
        self.assertFalse(any(proposed(text, z).values()))

    def test_copy_unicode_limits(self):
        text = "☕ café au lait 4.25"
        z = [0.]*(24+5*len(tokenize(text)))
        z[29], z[40], z[47] = 10., 10., 10.
        self.assertEqual(values(text, proposed(text, z)), dict(item="café au lait", paid="4.25", bill=""))

    def test_gradient_and_isolation(self):
        quote = SimpleNamespace(id="a", text="They quoted 45 for a repair.")
        question = SimpleNamespace(id="b", text="How much did I spend on coffee?")
        with tempfile.TemporaryDirectory() as tmp:
            binary = Path(tmp) / "net"
            v9_network.compile_net(binary)
            alone = v9_network.predict(binary, [question])
            for rows in ([quote, question], [question, quote]):
                scores = v9_network.predict(binary, rows)
                self.assertEqual(scores["b"], alone["b"])
                spans = proposed(question.text, scores["b"])
                self.assertIsNone(spans["paid"])
                self.assertIsNone(spans["bill"])

    def test_control_and_neural_use_no_external_predictions(self):
        cfg = json.loads(v9_model.RECIPE.read_bytes())["neural9"]
        self.assertEqual(cfg["intent"]["weights"], [1., 0.])
        self.assertEqual(cfg["event"]["prior"], 0.)
        self.assertEqual(cfg["fields"], dict(item=0., amount=0.))
        self.assertFalse(any(cfg["ready"]["weights"][2:]))
