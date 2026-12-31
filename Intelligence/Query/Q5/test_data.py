"""Run with python3 -BS Intelligence/Query/Q5/test_data.py after rebuilding Q4 splits."""

from collections import Counter
from hashlib import sha256
import json
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch

if __package__:
    from . import data
else:
    import data


def read(path):
    return data.groups(path.read_text(encoding="utf-8"))


class DataTests(unittest.TestCase):
    def setUp(self):
        temp = TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.out = Path(temp.name)
        self.pool = data.Data(self.out)

    def test_development_and_controls(self):
        for name, numbers in (("feedback", range(1, 6)), ("selection", range(6, 11))):
            dialogues = read(self.out / f"{name}.tsv")
            self.assertEqual([g[0].split("\t")[0] for g in dialogues],
                             [f"{f}{n:02d}" for f in data.FAMILIES for n in numbers])
            self.assertEqual({len(g) for g in dialogues}, {4})
        self.assertEqual((self.out / "regression.tsv").read_bytes(), (data.Q4 / "tune.tsv").read_bytes())
        seed = read(self.out / "seed.tsv")
        self.assertEqual(len(seed), 616)
        self.assertEqual(seed[:366], read(data.Q4 / "train.tsv")[-366:])
        self.assertEqual(len(set(map(data._keys, seed))), len(seed))

    def test_reproducible_budget_and_disjointness(self):
        reserved = set()
        for path in [*data.PRIOR, data.CHALLENGE, data.DEVELOPMENT, data.Q4 / "tune.tsv"]:
            reserved.update(data.utterances(path.read_text(encoding="utf-8").splitlines()))
        seen = set()
        for g in read(self.out / "seed.tsv"):
            seen.add(data._keys(g))
            self.assertTrue(reserved.isdisjoint(data.utterances(g)))
        replay = data.Data(self.out / "replay")
        counts = {family: 100 + i for i, family in enumerate(data.FAMILIES)}
        for i in range(4):
            path = self.pool.augment(i, counts, 3)
            mirrored = replay.augment(i, dict(reversed(counts.items())), 3)
            self.assertEqual(path.read_bytes(), mirrored.read_bytes())
            stats = self.pool.manifest["rounds"][i]
            self.assertEqual(stats["sha256"], sha256(path.read_bytes()).hexdigest())
            self.assertEqual(stats["reserved_overlap"], 0)
            by_family = Counter()
            for g in read(path):
                key = data._keys(g)
                self.assertFalse(key in seen)
                seen.add(key)
                self.assertTrue(reserved.isdisjoint(key))
                by_family[g[0].split("\t", 1)[0].removeprefix(f"q5r{i}")[:-4]] += 1
            self.assertEqual(by_family, counts)
        self.assertEqual(json.dumps(self.pool.manifest, sort_keys=True), json.dumps(replay.manifest, sort_keys=True))

    def test_drop_whole_dialogue_and_retry_until_full(self):
        self.pool.reserved.add("held turn")
        no = ("clarify", "-", "-", "-", "-")

        def fake(family, count, seed):
            yield [("discard this too", no), ("HELD  turn!", no)]
            yield [("first", no)]
            yield [("FIRST!", no)]
            yield [("second", no)]

        with patch.object(data, "generate", fake):
            groups = read(self.pool.augment(1, {"items": 2}, 17))
        self.assertEqual(list(map(data._keys, groups)), [("first",), ("second",)])
        stats = self.pool.manifest["rounds"][0]
        self.assertEqual((stats["rejected_duplicates"], stats["rejected_reserved"]), (1, 1))
        with self.assertRaises(ValueError):
            self.pool.augment(1, {"items": 3}, 18)
        for bad in ({"items": -1}, {"unknown": 2}, {"followup": 1.5}):
            with self.assertRaises(ValueError):
                self.pool.augment(2, bad, 18)


if __name__ == "__main__":
    unittest.main()
