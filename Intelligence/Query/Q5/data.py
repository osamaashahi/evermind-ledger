"""Prepare Q5 development splits and grow a disjoint, reproducible training pool."""

from collections import defaultdict
from hashlib import sha256
from itertools import zip_longest
from pathlib import Path
from random import Random
import re
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from prepare import EVAL, OUT, groups, normalize, utterances
from Q5.generate import FAMILIES, generate

Q4 = OUT / "q4"
PRIOR = [*EVAL, *(HERE.parent / name for name in (
    "Q2/Independent.tsv", "Q3/Novel.tsv", "Q3/Public.tsv", "Q4/Recovery.tsv"
)), Q4 / "human.tsv"]
CHALLENGE = HERE / "Challenge.tsv"
DEVELOPMENT = HERE / "Development.tsv"
CONTROL_SEED = 5729


def _keys(dialogue):
    return tuple(normalize(row.split("\t", 2)[1]) for row in dialogue)


def _stats(path, dialogues, reserved=None):
    text = "".join(line + "\n" for group in dialogues for line in group)
    if len(groups(text)) != len(dialogues):
        raise ValueError(f"Duplicate conversation ID in {path.name}")
    seen = utterances(text.splitlines())
    data = text.encode("utf-8")
    result = dict(dialogues=len(dialogues), turns=sum(map(len, dialogues)),
                  distinct=len(seen), sha256=sha256(data).hexdigest())
    if reserved is not None:
        result["reserved_overlap"] = len(reserved & seen)
        if result["reserved_overlap"]:
            raise ValueError(f"Unexpected overlap in {path.name}")
    path.write_bytes(data)
    return result


def _development():
    by_id = {g[0].split("\t", 1)[0]: g for g in groups(DEVELOPMENT.read_text(encoding="utf-8"))}
    expected = [f"{family}{i:02d}" for family in FAMILIES for i in range(1, 11)]
    if set(by_id) != set(expected) or any(len(g) != 4 for g in by_id.values()):
        raise ValueError("Expected ten four-turn development conversations per family")
    feedback, selection = [], []
    for key in expected:
        (feedback if int(key[-2:]) <= 5 else selection).append(by_id[key])
    return feedback, selection


def _controls(earlier):
    """Sample older sources evenly so large template pools don't crowd out small ones."""
    pools = defaultdict(list)
    for group in earlier:
        source = re.split(r"\d", group[0].split("\t", 1)[0], maxsplit=1)[0]
        pools[source].append(group)
    rng = Random(CONTROL_SEED)
    for pool in pools.values():
        rng.shuffle(pool)
    for batch in zip_longest(*pools.values()):
        yield from (g for g in batch if g is not None)


class Data:
    def __init__(self, out: Path):
        self.out = out
        out.mkdir(parents=True, exist_ok=True)
        train = (Q4 / "train.tsv").read_text(encoding="utf-8")
        tune = (Q4 / "tune.tsv").read_text(encoding="utf-8")
        prior = set()
        if len(PRIOR) != 12:
            raise ValueError("Check Q5 evaluation reservations before changing datasets")
        for path in PRIOR:
            prior.update(utterances(path.read_text(encoding="utf-8").splitlines()))
        # Membership checks use only normalized input text, never expected frames.
        challenge = utterances(CHALLENGE.read_text(encoding="utf-8").splitlines())
        development = utterances(DEVELOPMENT.read_text(encoding="utf-8").splitlines())
        q4_train = utterances(train.splitlines())
        q4_tune = utterances(tune.splitlines())
        if len(development) != 320 or development & (prior | challenge | q4_train | q4_tune):
            raise ValueError("Q5 development utterances must be unique and unseen")
        self.reserved = prior | challenge | development | q4_tune
        self.seen = set()
        feedback, selection = _development()
        self.manifest = dict(
            feedback=_stats(out / "feedback.tsv", feedback),
            selection=_stats(out / "selection.tsv", selection),
            regression=_stats(out / "regression.tsv", groups(tune)),
            q4_train_sha256=sha256(train.encode("utf-8")).hexdigest(),
            evaluation_sha256={p.name: sha256(p.read_bytes()).hexdigest() for p in [*PRIOR, CHALLENGE]},
            overlaps={name: dict(q4_train=len(keys & q4_train), q4_tune=len(keys & q4_tune),
                                 prior_evaluation=len(keys & prior))
                      for name, keys in (("Development", development), ("Challenge", challenge))},
            rounds=[],
        )

        # Retain Q4's authored and generated repair sequences. Only the older
        # controls are sampled. Reject entire conversations on a single match.
        controls, repairs = [], []
        for group in groups(train):
            (repairs if group[0].startswith(("q4a", "q4g")) else controls).append(group)
        if len(repairs) != 366:
            raise ValueError("Rebuild the frozen Q4 splits before training Q5")
        retained, rejected, repair_count = [], 0, 0
        for group in [*repairs, *_controls(controls)]:
            key = _keys(group)
            if key in self.seen or not self.reserved.isdisjoint(key):
                rejected += 1
                continue
            retained.append(group)
            repair_count += group[0].startswith(("q4a", "q4g"))
            self.seen.add(key)
            if len(retained) - repair_count == 250:
                break
        self.manifest["seed"] = dict(_stats(out / "seed.tsv", retained, self.reserved),
                                     control_seed=CONTROL_SEED, rejected=rejected,
                                     repairs=repair_count, controls=len(retained) - repair_count)

    def augment(self, index: int, counts: dict[str, int], seed: int) -> Path:
        if type(index) is not int or index < 0 or any(r["index"] == index for r in self.manifest["rounds"]):
            raise ValueError("Expected a new nonnegative round number")
        if set(counts) - set(FAMILIES) or any(type(n) is not int or n < 0 for n in counts.values()):
            raise ValueError("Expected nonnegative dialogue counts by family")
        dialogues, added = [], set()
        blocked, duplicates = 0, 0
        for family in FAMILIES:
            wanted = counts.get(family, 0)
            if not wanted:
                continue
            # Separate streams make each family's prefix independent of all
            # other families' budgets and the iteration order of counts.
            stream = Random(f"{seed}/{index}/{family}").getrandbits(64)
            accepted = 0
            for turns in generate(family, wanted * 100, stream):
                key = tuple(normalize(text) for text, _ in turns)
                if not self.reserved.isdisjoint(key):
                    blocked += 1
                    continue
                if key in self.seen or key in added:
                    duplicates += 1
                    continue
                added.add(key)
                accepted += 1
                group = f"q5r{index}{family}{accepted:04d}"
                dialogues.append(["\t".join((group, text, *frame)) for text, frame in turns])
                if accepted == wanted:
                    break
            else:
                raise ValueError(f"Could not fill {family} budget after overlap checks")
        path = self.out / f"round{index}.tsv"
        stats = _stats(path, dialogues, self.reserved)
        self.seen.update(added)
        self.manifest["rounds"].append(dict(stats, index=index, seed=seed, counts=dict(counts),
                                            rejected_reserved=blocked, rejected_duplicates=duplicates))
        return path
