"""Token features, CPU neural training, and exact-copy decoding primitives."""
import argparse
from collections import Counter
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from dataset import LABELS
from train import packed, publish
import v7_data
from v7_fit import CLASSES
from v7_spans import tokenize
import v9_data as data
from v9_data import V9

SEEDS = (907, 947)
EPOCHS = 14
NET = V9 / "network.cpp"
MAX_ITEM = 12


def compile_net(path):
    subprocess.run(["g++", "-std=c++17", "-O3", "-ffp-contract=off", "-Wall", "-Wextra", "-pedantic",
                    str(NET), "-o", str(path)], check=True)
    subprocess.run([str(path), "check"], check=True)


def kind(word):
    return 2 if word == "#num" else 3 if word == "#cur" else int(word[:1].isalpha())


def features(text, tokens):
    nums = [i for i, (w, _, _) in enumerate(tokens) if w == "#num"]
    for i, (w, start, end) in enumerate(tokens):
        keys = ["type:"+str(kind(w)), "w:"+w, "n:"+str(min(3, len(nums)))]
        if i < 2:
            keys.append("first:"+str(i))
        if len(tokens)-i <= 2:
            keys.append("end:"+str(len(tokens)-i))
        if nums:
            gap = min((j-i for j in nums), key=abs)
            keys.append("gap:"+str(max(-5, min(gap, 5))))
        raw = text[start:end]
        if kind(w) == 1:
            keys.append("case:"+("upper" if raw.isupper() else "title" if raw[0].isupper() else "lower"))
            keys.append("length:"+str(min(len(w), 8)))
            z = "^"+w+"$"
            keys.extend("c:"+z[j:j+3] for j in range(min(24, len(w))))
            if len(w) > 3:
                keys.extend(("s:"+w[-3:], "p:"+w[:3]))
        if i and tokens[i-1][2] == start:
            keys.append("joined:left")
        if i+1 < len(tokens) and tokens[i+1][1] == end:
            keys.append("joined:right")
        yield list(dict.fromkeys(keys))


def vocab(rows):
    freq = Counter()
    for r in rows:
        for keys in features(r.text, tokenize(r.text)):
            freq.update(keys)
    return {k: i for i, k in enumerate(sorted(k for k, n in freq.items() if n >= 2 or k.startswith("type:")))}


def targets(r, tokens, gold):
    item = end = paid = bill = -2
    if gold and gold.event:
        def match(value, numeric):
            if not value:
                return -1, -1
            matches = []
            for i, (w, a, _) in enumerate(tokens):
                if kind(w) != (2 if numeric else 1):
                    continue
                for j in range(i, min(len(tokens), i+(1 if numeric else MAX_ITEM))):
                    if not numeric and kind(tokens[j][0]) >= 2:
                        break
                    if r.text[a:tokens[j][2]] == value:
                        matches.append((i, j))
            return matches[0] if len(matches) == 1 else (-2, -2)
        item, end = match(gold.item, False)
        paid, _ = match(gold.paid, True)
        bill, _ = match(gold.bill, True)
    intent = -1 if r.id.startswith(("V6X", "V6Y")) else LABELS.index(r.label)
    reason = CLASSES.index(r.reason) if getattr(r, "reason", "") in CLASSES else -1
    repeat = 4 if r.id.startswith(("V9P", "V9T")) else 1 if "-" in r.id else 2
    return [intent, r.event, -1 if r.ready is None else r.ready, reason, item, end, paid, bill, repeat]


def encode(rows, mapping, fit=False):
    source = data.annotations() if fit else {}
    lines = [f"{len(mapping)} {len(rows)}"]
    for r in rows:
        tokens = tokenize(r.text)
        if not tokens:
            raise ValueError(f"No input at {r.id}")
        if fit:
            gold = r if isinstance(r, v7_data.Example) else source.get(r.id)
            header = targets(r, tokens, gold)
        else:
            header = [-2]*8+[1]
        lines.append(" ".join(map(str, [*header, len(tokens)])))
        for (w, _, _), keys in zip(tokens, features(r.text, tokens), strict=True):
            ids = [mapping[k] for k in keys if k in mapping]
            lines.append(" ".join(map(str, [kind(w), len(ids), *ids])))
    return ("\n".join(lines)+"\n").encode()


def vocab_path(extra):
    return V9 / ("vocabulary.json" if extra else "control_vocabulary.json")


def model_path(extra, seed):
    return V9 / (("neural" if extra else "control") + f"_{seed}.bin")


def fit(binary, extra, seed, check):
    if sys.byteorder != "little":
        raise ValueError("Model files require little-endian float32")
    rows = data.training(extra)
    mapping = vocab(rows)
    publish(vocab_path(extra), packed(mapping) + "\n", check)
    print("Training", seed, "extra", extra, "rows", len(rows), "features", len(mapping), flush=True)
    with tempfile.TemporaryDirectory() as tmp:
        dest = Path(tmp) / "model"
        subprocess.run([str(binary), "train", str(dest), str(seed), str(EPOCHS)],
                       input=encode(rows, mapping, fit=True), check=True)
        path = model_path(extra, seed)
        if check:
            if dest.read_bytes() != path.read_bytes():
                raise ValueError(f"Changed parameters at {path}")
        else:
            path.write_bytes(dest.read_bytes())


def predict(binary, rows, extra=True):
    mapping = json.loads(vocab_path(extra).read_bytes())
    raw = encode(rows, mapping)
    scores = []
    for seed in SEEDS:
        path = model_path(extra, seed)
        result = subprocess.run([str(binary), "score", str(path)], input=raw, capture_output=True, check=True)
        scores.append([list(map(float, line.split())) for line in result.stdout.splitlines()])
    out = {}
    for r, *pred in zip(rows, *scores, strict=True):
        vector = [sum(xs)/len(xs) for xs in zip(*pred, strict=True)]
        if len(vector) != 24 + 5*len(tokenize(r.text)):
            raise ValueError("Unexpected neural score length")
        out[r.id] = vector
    return out


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("binary", type=Path)
    p.add_argument("action", choices=("build", "neural", "control"))
    p.add_argument("--seed", type=int, choices=SEEDS)
    p.add_argument("--check", action="store_true")
    args = p.parse_args()
    binary = args.binary.resolve()
    if args.action == "build":
        compile_net(binary)
    else:
        for seed in ([args.seed] if args.seed else SEEDS):
            fit(binary, args.action == "neural", seed, args.check)
