"""Prepare QA training splits in .build. No evaluation label is consumed."""
import collections
import hashlib
import json
from pathlib import Path
import random
import re
import subprocess
import sys
import unicodedata

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
OUT = ROOT / ".build" / "query"
ASSETS = ROOT / "EvermindTests" / "IntentResearch" / "Assets"
EVAL = sorted(ASSETS.glob("Retrieval*.tsv")) + [HERE / "Legacy.tsv", HERE / "Blind.tsv"]


def normalize(text):
    return " ".join(re.findall(r"\w+", unicodedata.normalize("NFKC", text).casefold()))


def groups(lines):
    result = collections.defaultdict(list)
    for row in lines.splitlines():
        key, text, *rest = row.split("\t")
        if not text.strip() or len(rest) != 5:
            raise ValueError("invalid dialogue data")
        result[key].append(row)
    return list(result.values())


def utterances(rows):
    return {normalize(row.split("\t", 2)[1]) for row in rows}


def prepare():
    OUT.mkdir(parents=True, exist_ok=True)
    held = set()
    digest = {}
    for path in EVAL:
        held.update(utterances(path.read_text(encoding="utf-8").splitlines()))
        digest[path.name] = hashlib.sha256(path.read_bytes()).hexdigest()
    generated = subprocess.check_output([sys.executable, "-BS", str(HERE / "augment.py")], text=True)
    sources = [("authored", (HERE / "Authored.tsv").read_text(encoding="utf-8")), ("generated", generated)]
    contrast = subprocess.check_output([sys.executable, "-BS", str(HERE / "contrast.py")], text=True)
    sources.append(("contrast", contrast))
    train, validation = [], []
    stats = {}
    for name, data in sources:
        all_groups = groups(data)
        eligible = [g for g in all_groups if held.isdisjoint(utterances(g))]
        random.Random(73).shuffle(eligible)
        # Keep complete dialogues together. Authored validation is closer to
        # open-ended English than another sample from the template generator.
        boundary = len(eligible) // 4 if name == "authored" else 0
        validation.extend(eligible[:boundary])
        train.extend(eligible[boundary:])
        stats[name] = {"raw": len(data.splitlines()), "dialogues": len(all_groups),
                       "retained": sum(map(len, eligible)), "retained_dialogues": len(eligible)}
    reserved = set().union(*(utterances(g) for g in validation))
    train = [g for g in train if reserved.isdisjoint(utterances(g))]
    for name, partition in [("train", train), ("validation", validation)]:
        rows = [row for g in partition for row in g]
        assert rows and held.isdisjoint(utterances(rows))
        content = ("\n".join(rows) + "\n").encode("utf-8")
        (OUT / (name + ".tsv")).write_bytes(content)
        stats[name] = {"turns": len(rows), "dialogues": len(partition), "distinct": len(utterances(rows)),
                       "sha256": hashlib.sha256(content).hexdigest()}
    stats["evaluation_sha256"] = digest
    print(json.dumps(stats, indent=2, sort_keys=True))


if __name__ == "__main__":
    prepare()
