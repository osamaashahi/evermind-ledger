"""Exercise the Q5 learner using invented features, without any corpora."""

import json
import tempfile
import unittest
from pathlib import Path

from learn import configs, fit


class LearningTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.source = Path(tmp.name, "turns.jsonl")
        self.output = Path(tmp.name, "model.json")

    def write(self, records):
        self.source.write_text("".join(json.dumps(dict(gold=g, features=v)) + "\n"
                                       for g, v in records), encoding="utf-8")

    def test_fit(self):
        examples = [(1, [["common", "wrong"], ["common", "right"]]),
                    (0, [["right"], ["wrong"]]),
                    (2, [["wrong"], ["unlikely"], ["right"]])]
        self.write(examples * 5 + [(-1, [["not-a-target"], ["skip"]]), (0, [["forced"]])])
        for config in configs(0, None, 125):
            with self.subTest(config=config):
                stats = fit([self.source], config, self.output)
                self.assertEqual([stats[k] for k in ("turns", "missing", "forced", "trained", "features")],
                                 [17, 1, 1, 15, 3])
                content = self.output.read_bytes()
                model = json.loads(content)
                self.assertEqual(model["format"], 5)
                self.assertEqual(model["prior"], config["prior"])
                self.assertLessEqual(model["weights"].keys(), {"right", "wrong", "unlikely"})
                for gold, choices in examples:
                    scores = [sum(model["weights"].get(k, 0) for k in v) for v in choices]
                    scores[0] += model["prior"]
                    self.assertEqual(max(range(len(scores)), key=scores.__getitem__), gold)
                fit([self.source], config, self.output)
                self.assertEqual(content, self.output.read_bytes())

    def test_invalid_features(self):
        for record in [(2, [["x"], ["y"]]), (-1, []), (False, [["x"], ["y"]]),
                       (1, [["x", "x"], ["y"]]), (0, [["x"], [1]])]:
            self.write([(0, [["x"], ["y"]]), record])
            with self.assertRaises(ValueError):
                fit([self.source], configs(0, None, 1)[0], self.output)

    def test_adaptation(self):
        for winner in configs(0, None, 125):
            updated = configs(1, winner, 125)
            self.assertEqual(updated, configs(1, winner, 125))
            self.assertEqual(len(updated), 3)
            self.assertEqual(sorted(c["trust"] for c in updated), [0.4, 1, 1.6])
            same = next(c for c in updated if c["name"] == winner["name"])
            self.assertEqual(same["prior"], winner["prior"])


if __name__ == "__main__":
    unittest.main()
