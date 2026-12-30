import unittest
from collections import Counter

from dataset import LABELS, Row, canonical
from model import tokens
from v3_data import records
from v4_data import fingerprint
from v5_folds import audit, folds, training_rows


class TrainingFolds(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.rows = training_rows()
        cls.assignment = folds(cls.rows)

    def test_training_snapshot_and_balance(self):
        self.assertEqual(fingerprint(self.rows),
                         "32487d404293c326ed49848249f6b97bdcf8cd4403d6c1366d368cd8d84368cc")
        report = audit(self.rows, self.assignment)
        self.assertEqual((report["rows"], report["groups"]), (12332, 5202))
        self.assertFalse(any(report["leaks"].values()))
        sizes = Counter(self.assignment)
        self.assertEqual(set(sizes), set(range(5)))
        self.assertLessEqual(max(sizes.values()) - min(sizes.values()), 2)
        for label in LABELS:
            counts = [split["classes"][label] for split in report["splits"]]
            self.assertLessEqual(max(counts) - min(counts), 1)

    def test_membership_independent_of_input_order(self):
        self.assertEqual(self.assignment, folds(self.rows[::-1])[::-1])

    def test_sources_stay_together(self):
        by_id = {r.id: f for r, f in zip(self.rows, self.assignment, strict=True)}
        self.assertEqual(len(by_id), len(self.rows))
        for i in range(0, 4860, 6):
            self.assertEqual(len(set(self.assignment[i:i+6])), 1)
        owner_folds = {}
        for row in records("train"):
            owner = row["repo"].split("/")[0].casefold()
            fold = by_id[row["id"]]
            self.assertEqual(owner_folds.setdefault(owner, fold), fold)
        self.assertEqual(len(owner_folds), 624)
        # Check actual adjacency in the source files independently of pair IDs.
        pairs = [r.id for r in self.rows if r.id.startswith("K") or r.id.endswith(("P", "N"))]
        self.assertEqual(len(pairs), 2 * 2419)
        for a, b in zip(pairs[::2], pairs[1::2], strict=True):
            self.assertEqual(by_id[a], by_id[b], a)

    def test_normalized_matches_and_transitive_links(self):
        for normalize in (canonical, lambda text: tuple(tokens(text))):
            seen = {}
            for row, fold in zip(self.rows, self.assignment, strict=True):
                self.assertEqual(seen.setdefault(normalize(row.text), fold), fold, row.id)
        rows = [Row("A01", "purchase", "Tea 12.50?"), Row("K001", "purchase", "tea 8"),
                Row("K002", "plan", "buy tea"), Row("A02", "plan", "BUY TEA!")]
        self.assertEqual(len(set(folds(rows))), 1)

    def test_audit_rejects_leak(self):
        broken = self.assignment.copy()
        broken[0] = (broken[0] + 1) % 5
        with self.assertRaisesRegex(ValueError, "seed"):
            audit(self.rows, broken)


if __name__ == "__main__":
    unittest.main()
