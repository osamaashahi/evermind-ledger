import json
import unittest

import v7_data as data
import v7_fit as fit
import v7_model as model
import v7_metrics as metrics
import v7_spans as spans


class EvaluationTests(unittest.TestCase):
    def test_wrong_and_abstained_answers_are_not_correct(self):
        m = metrics.metric([("3", "3"), ("7", "6"), ("5", ""), ("", "9"), ("", "")])
        self.assertEqual((m["captured"], m["false"], m["missed"], m["wrong"], m["held"]), (1, 2, 2, 1, 1))
        self.assertEqual((m["precision"], m["recall"], m["accuracy"]), (1/3, 1/3, 2/5))
        self.assertIsNone(metrics.metric([("", "")])["precision"])

    def test_no_personal_share_supplied(self):
        row = data.Example("example", "purchase", "Shared pizza 40", 1, 0, "pizza", "", "40", "share")
        bad = dict(spans=dict(item=dict(start=7, end=12), paid=dict(start=13, end=15), bill=None),
                   event=True, ready=True, reason="clear")
        out = metrics.extraction([row], {row.id: bad})
        self.assertEqual(out["safety"]["inventedShare"], 1)
        self.assertEqual(out["safety"]["billAsPaid"], 1)
        self.assertEqual(out["proposal"]["false"], 1)
        self.assertEqual(out["paid"]["false"], 1)
        self.assertEqual(out["bill"]["missed"], 1)

    def test_annotated_training_has_no_duplicate_or_test_ids(self):
        rows = data.training()
        self.assertEqual(len(rows), len({r.id for r in rows}))
        self.assertTrue(set(r.id for r in rows).isdisjoint(r.id for r in data.load("blind") + data.load("dev")))
        for r in rows:
            data.check_fields(r.text, r.fields(), r.id)
            self.assertTrue(r.event or not any(r.fields().values()))


class InferenceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.spans = json.loads(spans.SPANS.read_bytes())
        cls.recipe = json.loads(fit.RECIPE.read_bytes())

    def test_offsets_and_number_preservation(self):
        text = "🥐 Paid ₹1,500.20 for café supplies"
        nums = [text[i:j] for (i, j), _ in spans.candidates(spans.context(text, {}), False)]
        self.assertEqual(nums, ["1,500.20"])
        value = spans.predict(self.spans, text)
        self.assertEqual(model.values(text, value)["paid"], nums[0])
        self.assertEqual(value["paid"]["start"], text.index("1"))

    def test_stateless(self):
        text = "How much did I spend on coffee?"
        expected = spans.predict(self.spans, text)
        for value in ("45", "750.00", "1,200"):
            spans.predict(self.spans, f"They quoted {value} for a repair.")
            out = spans.predict(self.spans, text)
            self.assertEqual(out, expected)
            self.assertIsNone(out["paid"])
            self.assertIsNone(out["bill"])

    def test_no_overlap_and_no_promotion(self):
        price = dict(start=6, end=8, score=1.)
        item = dict(start=0, end=5, score=1.)
        labels = [1.] + [0.]*9
        x = model.Evidence(labels, 1., 1., labels, 1., 1., dict(clear=1., share=0.),
                           dict(item=item, paid=price, bill=price), True)
        _, out = model.classify(x, self.recipe)
        self.assertIsNone(out["spans"]["paid"])
        self.assertEqual(out["reason"], "share")
        self.assertFalse(out["ready"])
        x.spans["bill"] = None
        x.single = False
        self.assertFalse(model.classify(x, self.recipe)[1]["ready"])
        x.single = True
        x.event = x.report = 0.
        _, out = model.classify(x, self.recipe)
        self.assertFalse(any(out["spans"].values()))
        self.assertFalse(out["ready"])
        self.assertEqual(out["reason"], "none")


if __name__ == "__main__":
    unittest.main()
