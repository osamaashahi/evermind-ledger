"""Rebuild Q3 data from frozen Q1/Q2 splits and new training sources."""

from hashlib import sha256
import json
from pathlib import Path
import random
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from prepare import EVAL, OUT, groups, utterances

TARGET = OUT / "q3"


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
    base = load(OUT / "train.tsv") + load(OUT / "q2/extra.tsv")
    tune = load(OUT / "q2/tune.tsv")
    old = EVAL + [HERE.parent / "Q2/Independent.tsv"]
    new = [HERE / "Novel.tsv", HERE / "Public.tsv"]
    reserved = messages([row for path in old for row in load(path)])
    manifest = {}
    for path, expected, size in zip(new, (60, 150), (3, 1), strict=True):
        dialogues = load(path)
        assert len(dialogues) == expected and all(len(g) == size for g in dialogues)
        queries = messages(dialogues)
        manifest[path.stem] = dict(sha256=sha256(path.read_bytes()).hexdigest(),
                                   shared_with_prior_training=len(queries & messages(base)),
                                   shared_with_prior_tuning=len(queries & messages(tune)),
                                   shared_with_earlier_tests=len(queries & reserved))
        reserved.update(queries)
    train = [g for g in base if not reserved & utterances(g)]
    validation = [g for g in tune if not reserved & utterances(g)]
    taken = reserved | messages(train) | messages(validation)
    fresh = [g for g in load(HERE / "Teach.tsv") if not taken & utterances(g)]
    random.Random(5187).shuffle(fresh)
    idx = len(fresh) // 5
    validation.extend(fresh[:idx])
    train.extend(fresh[idx:])
    generated = groups(subprocess.check_output([sys.executable, "-BS", str(HERE / "expand.py")], text=True))
    avoid = reserved | messages(validation)
    train.extend(g for g in generated if not avoid & utterances(g))
    assert messages(train).isdisjoint(avoid) and messages(validation).isdisjoint(reserved)
    manifest.update(train=export("train", train), validation=export("tune", validation),
                    fresh_training=len(fresh[idx:]) * 5, fresh_validation=idx * 5,
                    generated_turns=sum(len(g) for g in generated if not avoid & utterances(g)))
    return manifest


if __name__ == "__main__":
    print(json.dumps(split(), indent=2, sort_keys=True))
