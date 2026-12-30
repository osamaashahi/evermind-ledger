import io
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from dataset import LABELS, Row
from independent_evaluate import CUTOFF, load_scores, review, unique_rows, validate, verify_replay
from v4_data import evaluation_sets
from v4_evaluate import partitions


class IndependentTests(unittest.TestCase):
    def test_snapshot_covers_each_message_once_excluding_overlapping_slices(self):
        sections = partitions(evaluation_sets(True))
        rows = unique_rows(sections)
        self.assertEqual(len(rows), 3364 + 398 + 328)
        self.assertEqual(len(load_scores(rows)), len(rows))
        with self.assertRaises(ValueError):
            load_scores(rows[::-1])
        sections["groups"]["duplicate"] = rows[:1]
        with self.assertRaises(ValueError):
            unique_rows(sections)

    def test_reject_invalid_probability_vectors(self):
        row = Row("x", "other", "test")
        for v in ([1] * 9, [0] * 10, [True] + [0] * 9, [0] * 9 + [float("nan")],
                  [-.1, 1.1] + [0] * 8, [1/9] * 10):
            with self.assertRaises(ValueError):
                validate(row, v)

    def test_replay_checks_scores_order_labels_cutoffs_and_length(self):
        row = Row("x", "plan", "test")
        scores = [CUTOFF, 1 - CUTOFF] + [0] * 8
        record = dict(scores=scores, label="purchase", decision="purchase")

        def replay(items):
            stream = io.StringIO("".join(json.dumps(r) + "\n" for r in items))
            verify_replay([row], {"x": scores}, stream)

        replay([record])
        for bad in ([], [record, record], [dict(record, label="question")],
                    [dict(record, decision="abstain")], [dict(record, scores=[1] + [0] * 9)]):
            with self.assertRaises(ValueError):
                replay(bad)

        tie = [0.5, 0.5] + [0] * 8
        verify_replay([row], {"x": tie}, [json.dumps(dict(scores=tie, label="purchase", decision="abstain"))])

    def test_review_is_text_free_and_never_overwrites(self):
        groups = {"test": [Row("x", "plan", "do not export this message")]}
        vectors = {"example": {"x": [1.] + [0.] * (len(LABELS) - 1)}}
        with TemporaryDirectory() as tmp:
            path = Path(tmp) / "decisions.csv"
            review(path, groups, vectors, {"example": CUTOFF})
            self.assertEqual(path.read_text().splitlines()[1], "test,x,plan,purchase,purchase,1.0")
            with self.assertRaises(FileExistsError):
                review(path, groups, vectors, {"example": CUTOFF})
