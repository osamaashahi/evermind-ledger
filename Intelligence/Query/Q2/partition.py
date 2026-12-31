"""Build the verifier splits and disjoint Q1 cross-fitting folds."""

from collections import defaultdict
from hashlib import sha256
import json
from pathlib import Path
import random
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from prepare import EVAL, OUT, groups, normalize, utterances

DEST = OUT / "q2"
FOLDS = 5


def read(path):
    return path.read_text(encoding="utf-8").splitlines()


def texts(dialogues):
    return utterances(line for group in dialogues for line in group)


def save(name, dialogues):
    rows = [line for group in dialogues for line in group]
    assert rows and len(groups("\n".join(rows))) == len(dialogues)
    data = ("\n".join(rows) + "\n").encode()
    (DEST / (name + ".tsv")).write_bytes(data)
    return dict(turns=len(rows), dialogues=len(dialogues), distinct=len(utterances(rows)),
                sha256=sha256(data).hexdigest())


def folds(base):
    # Same opening means the contrastive continuations belong together.
    by_opening = defaultdict(list)
    for group in base:
        by_opening[normalize(group[0].split("\t")[1])].append(group)
    clusters = list(by_opening.values())
    random.Random(7149).shuffle(clusters)
    partitions = [[] for _ in range(FOLDS)]
    for i, cluster in enumerate(clusters):
        partitions[i % FOLDS].extend(cluster)
    assert sum(map(len, partitions)) == len(base)
    counts = {}
    for fold, targets in enumerate(partitions):
        reserved = texts(targets)
        # Purge whole fit dialogues even on a collision in a later turn.
        train = [g for g in base if reserved.isdisjoint(utterances(g))]
        assert not texts(train) & reserved
        counts[str(fold)] = dict(fit=save(f"fit{fold}", train), predict=save(f"predict{fold}", targets))
    return counts


def partition():
    DEST.mkdir(exist_ok=True)
    q1 = groups((OUT / "train.tsv").read_text())
    validation = groups((OUT / "validation.tsv").read_text())
    old = set().union(*(utterances(read(path)) for path in EVAL))
    test = HERE / "Independent.tsv"
    independent = utterances(read(test))
    held = old | independent
    base = [g for g in q1 if held.isdisjoint(utterances(g))]
    val = [g for g in validation if held.isdisjoint(utterances(g))]
    reserved = held | texts(q1) | texts(validation)
    authored = groups((HERE / "Teach.tsv").read_text())
    generated = groups(subprocess.check_output([sys.executable, "-BS", str(HERE / "boundaries.py")], text=True))
    references = groups(subprocess.check_output([sys.executable, "-BS", str(HERE / "references.py")], text=True))
    extra = []
    for source in (authored, generated):
        families = defaultdict(list)
        for group in source:
            families[group[0].split("\t")[0].split("_")[0]].append(group)
        eligible = [family for family in families.values() if not texts(family) & reserved]
        random.Random(453).shuffle(eligible)
        # Keep related positive and negative examples on the same side.
        cutoff = len(eligible) // 5
        val.extend(g for family in eligible[:cutoff] for g in family)
        extra.extend(family for family in eligible[cutoff:])
    # These targeted contrasts were added after inspecting validation.
    # Validation stays fixed. Neither branch can overlap any reserved text.
    extra.extend([g] for g in references if not utterances(g) & reserved)
    validation_text = texts(val)
    supplement = [g for family in extra if not texts(family) & validation_text for g in family]
    assert not (texts(base) | texts(supplement)) & (held | validation_text)
    assert not texts(supplement) & texts(q1)
    assert len(read(test)) == 180
    return dict(independent=sha256(test.read_bytes()).hexdigest(),
                independent_shared_with_q1_training=len(independent & texts(q1)),
                independent_shared_with_older_tests=len(independent & old),
                folds=folds(base), supplemental=save("extra", supplement), validation=save("tune", val))


if __name__ == "__main__":
    print(json.dumps(partition(), sort_keys=True, indent=2))
