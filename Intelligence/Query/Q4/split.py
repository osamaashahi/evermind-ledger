"""Rebuild Q4 data from frozen Q3 splits and new training sources."""

from hashlib import sha256
import json
from pathlib import Path
import random
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from prepare import EVAL, OUT, groups, utterances

TARGET = OUT / "q4"


def load(path):
    return groups(path.read_text(encoding="utf-8"))


def messages(dialogues):
    return utterances(line for group in dialogues for line in group)


def export(name, dialogues):
    rows = [line for dialogue in dialogues for line in dialogue]
    data = ("\n".join(rows) + "\n").encode("utf-8")
    assert rows and len(groups(data.decode())) == len(dialogues)
    (TARGET / (name + ".tsv")).write_bytes(data)
    return dict(dialogues=len(dialogues), turns=len(rows), distinct=len(utterances(rows)),
                sha256=sha256(data).hexdigest())


def split():
    TARGET.mkdir(exist_ok=True)
    train = load(OUT / "q3/train.tsv")
    tune = load(OUT / "q3/tune.tsv")
    prior = EVAL + [HERE.parent / path for path in ("Q2/Independent.tsv", "Q3/Novel.tsv", "Q3/Public.tsv")]
    assert len(prior) == 10
    reserved = messages([g for path in prior for g in load(path)])
    manifest = {}
    for path, length in ((HERE / "Recovery.tsv", 4), (HERE / "Human.tsv", 2)):
        source = path.read_text(encoding="utf-8")
        if length == 2:
            assert source.startswith("#")
            source = source.split("\n", 1)[1]
            (TARGET / "human.tsv").write_text(source, encoding="utf-8")
        data = groups(source)
        assert len(data) == 50 and all(len(g) == length for g in data)
        keys = messages(data)
        assert len(keys) == 50 * length
        manifest[path.stem] = dict(sha256=sha256(path.read_bytes()).hexdigest(),
                                   prior_training=len(keys & messages(train)),
                                   prior_validation=len(keys & messages(tune)),
                                   prior_evaluation=len(keys & reserved))
        reserved.update(keys)
    train = [g for g in train if reserved.isdisjoint(utterances(g))]
    tune = [g for g in tune if reserved.isdisjoint(utterances(g))]
    authored = load(HERE / "Repair.tsv")
    generated = groups(subprocess.check_output([sys.executable, "-BS", str(HERE / "augment.py")], text=True))
    random.Random(812).shuffle(authored)
    # Whole conversations, author-written examples only for validation.
    held = reserved | messages(train) | messages(tune)
    eligible = [g for g in authored if held.isdisjoint(utterances(g))]
    dev = eligible[:len(authored) // 4]
    assert len(dev) >= 8
    tune.extend(dev)
    avoid = reserved | messages(tune)
    for name, dialogues in (("earlier", train), ("authored", authored), ("generated", generated)):
        retained = [g for g in dialogues if avoid.isdisjoint(utterances(g))]
        manifest[name] = dict(dialogues=len(retained), turns=sum(map(len, retained)))
        if dialogues is not train:
            train.extend(retained)
    assert messages(train).isdisjoint(avoid) and messages(tune).isdisjoint(reserved)
    manifest.update(train=export("train", train), validation=export("tune", tune),
                    new_validation=sum(map(len, dev)))
    return manifest


if __name__ == "__main__":
    print(json.dumps(split(), indent=2, sort_keys=True))
