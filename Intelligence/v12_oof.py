"""Fit two V11 seeds per training fold and score only unseen messages."""
import argparse
from collections import defaultdict
from concurrent.futures import ThreadPoolExecutor
from hashlib import sha256
import json
from pathlib import Path
import subprocess

from dataset import ROOT
from train import packed, publish, results
from v5_folds import _keys
from v9_data import read_csv
import v11_data
import v11_network as net

V12 = ROOT / "V12"
FOLDS = 5


def digest(data):
    return sha256(data).hexdigest()


def keys(rows):
    yield from _keys(rows)
    authors = {x["id"]: x["author_group"] for n in (9, 10, 11)
               for x in read_csv(ROOT / f"V{n}" / "credits.csv")}
    for i, r in enumerate(rows):
        if r.id in authors:
            yield i, ("author", authors[r.id])
        if r.id.startswith(("V6X", "V6Y")):
            yield i, ("siblings", r.id[:-1])
        for prefix, size in (("V9S", 20), ("V10S", 22)):
            if r.id.startswith(prefix):
                yield i, (prefix, (int(r.id[len(prefix):])-1)//size)


def partition(rows):
    """Join overlapping accounts, templates, paired examples and normalized text."""
    parent = list(range(len(rows)))

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    first = {}
    for i, key in keys(rows):
        parent[root(i)] = root(first.setdefault(key, i))
    groups = defaultdict(list)
    for i in range(len(rows)):
        groups[root(i)].append(i)
    sizes = [0]*FOLDS
    assignments = {}
    for group in sorted(groups.values(), key=lambda g: (-len(g), rows[g[0]].id)):
        f = min(range(FOLDS), key=sizes.__getitem__)
        sizes[f] += len(group)
        for i in group:
            assignments[rows[i].id] = f
    if len(assignments) != len(rows):
        raise ValueError("Repeated training ID")
    return assignments


def split(rows, folds, f):
    return ([r for r in rows if folds[r.id] != f], [r for r in rows if folds[r.id] == f])


def build_fold(directory, binary, rows, folds, f):
    train, held = split(rows, folds, f)
    vocab = net.vocab(train)
    work = directory / str(f)
    work.mkdir(exist_ok=True)
    examples = net.encode(train, vocab, fit=True)
    unseen = net.encode(held, vocab)
    print("Fold", f, "training", len(train), "scoring", len(held), flush=True)
    meta = dict(fold=f, train=len(train), held=len(held), trainSha256=digest(examples),
                heldSha256=digest(unseen), vocabularySha256=digest(packed(vocab).encode()), seeds=[])
    models = []
    for seed in net.SEEDS:
        path = work / f"{seed}.bin"
        with (work / f"{seed}.log").open("w") as stream:
            subprocess.run([binary, "train", path, str(seed), str(net.EPOCHS)], input=examples,
                           check=True, stderr=stream)
        out = subprocess.run([binary, "score", path], input=unseen, capture_output=True, check=True)
        models.append(out.stdout.splitlines())
        meta["seeds"].append(dict(seed=seed, model=digest(path.read_bytes())))
    with (work / "predictions.jsonl").open("w") as output:
        for r, a, b in zip(held, *models, strict=True):
            logits = [(float(x)+float(y))/2 for x, y in zip(a.split(), b.split(), strict=True)]
            print(packed([r.id, logits]), file=output)
    meta["scores"] = digest((work / "predictions.jsonl").read_bytes())
    print("Finished fold", f, flush=True)
    return meta


def load(directory, rows):
    folds = partition(rows)
    manifest = json.loads((V12 / "folds.json").read_bytes())
    if manifest["assignment"] != digest(packed(folds).encode()):
        raise ValueError("Fold membership changed")
    for f in range(FOLDS):
        file = directory / str(f) / "predictions.jsonl"
        if digest(file.read_bytes()) != manifest["folds"][f]["scores"]:
            raise ValueError(f"Rebuild fold {f} with matching training code")
        for row, line in zip(split(rows, folds, f)[1], file.read_bytes().splitlines(), strict=True):
            key, z = json.loads(line)
            if row.id != key or len(z) != net.GLOBAL + net.LOCAL*len(net.tokenize(row.text)):
                raise ValueError("Invalid held-out scores")
            yield row, z


def run(directory, jobs, check):
    directory = directory.resolve()
    directory.mkdir(exist_ok=True, parents=True)
    binary = directory / "net"
    net.compile_net(binary)
    rows = v11_data.training()
    folds = partition(rows)
    with ThreadPoolExecutor(jobs) as pool:
        futures = [pool.submit(build_fold, directory, binary, rows, folds, f) for f in range(FOLDS)]
        meta = [t.result() for t in futures]
    publish(V12 / "folds.json", results(dict(assignment=digest(packed(folds).encode()), folds=meta)), check)


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("directory", type=Path)
    p.add_argument("--jobs", type=int, choices=range(1, FOLDS+1), default=3)
    p.add_argument("--check", action="store_true")
    args = p.parse_args()
    run(args.directory, args.jobs, args.check)
