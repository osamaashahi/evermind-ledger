"""Development-only tests for ranking and adaptive allocation."""
from collections import Counter
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

import pipeline as lab


class PipelineTests(unittest.TestCase):
    def test_denominators_and_gate(self):
        metrics = lab.summarize(Counter(correct=7, refused=2, missed=1, dates=1, unsupported=1))
        self.assertEqual((metrics["accuracy"], metrics["precision"], metrics["recall"]), (9/12, 7/9, 7/9))
        self.assertEqual(lab.priority(metrics), 6)
        for data in (Counter(), Counter(refused=7), Counter(correct=1000, unsupported=1),
                     Counter(correct=1000, dates=1, dropped=1), Counter(correct=90, missed=3)):
            self.assertFalse(lab.reached({"dev": lab.summarize(data)}))
        self.assertTrue(lab.reached({"dev": lab.summarize(Counter(correct=98, missed=2))}))

    def test_budget_and_feedback_are_isolated(self):
        errors = {k: Counter(correct=20) for k in lab.FAMILIES}
        errors["withdraw"] = Counter(dates=4, correct=16)
        errors["reset"] = Counter(missed=4, correct=16)
        for n in (8, 25, 511, 1024):
            counts = lab.allocate(errors, n)
            self.assertEqual(sum(counts.values()), n)
            self.assertTrue(all(v > 0 for v in counts.values()))
        self.assertGreater(counts["withdraw"], counts["reset"])
        self.assertGreater(counts["reset"], counts["items"])

        def result(outcome, feedback):
            scores = {s: lab.summarize(Counter(correct=19, **{outcome: 1})) for s in lab.RANKING}
            scores["feedback"] = lab.summarize(Counter({feedback: 20}))
            return dict(scores=scores)
        self.assertEqual(lab.rank(result("dates", "correct")), lab.rank(result("dates", "missed")))
        self.assertLess(lab.rank(result("missed", "missed")), lab.rank(result("items", "correct")))

    def test_evaluator_rejects_missing_reordered_and_invalid_scores(self):
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp)
            for split in lab.SPLITS:
                (path / f"{split}.tsv").write_text("items01\tExample\n")
            text = "".join(f"{s}\titems01\t0\tcorrect\t0\t0\n" for s in lab.SPLITS)
            for damaged in (text.splitlines()[0], text.replace("selection", "feedback"),
                            text.replace("correct", "unknown"), text.replace("\t0\t0", "\t0\t3")):
                with patch.object(lab.subprocess, "check_output", return_value=damaged):
                    with self.assertRaises(ValueError):
                        lab.evaluate(path, "name", "guard")
            with patch.object(lab.subprocess, "check_output", return_value=text):
                result = lab.evaluate(path, "name", "guard")
                self.assertEqual(lab.rank(result), (0, 0, -2))


if __name__ == "__main__":
    unittest.main()
