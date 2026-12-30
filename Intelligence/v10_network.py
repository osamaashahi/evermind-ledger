"""Train the V10 role classifier and product span model with a shared contextual encoder."""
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
import v10_data as data
from v10_data import V10, ROLES
from v9_network import features as basic, kind

SEEDS = (1009, 1021)
EPOCHS = 15
NET = V10 / "network.cpp"
MAX_ITEM = 12


def compile_net(path):
    subprocess.run(["g++", "-std=c++17", "-O3", "-ffp-contract=off", "-Wall", "-Wextra", "-pedantic",
                    str(NET), "-o", str(path)], check=True)
    subprocess.run([str(path), "check"], check=True)


def features(text, tokens):
    for i, keys in enumerate(basic(text, tokens)):
        w, a, b = tokens[i]
        if w == "#num":
            raw = text[a:b]
            left = tokens[i-1][0] if i else ""
            right = tokens[i+1][0] if i+1 < len(tokens) else ""
            keys.extend(["digits:"+str(min(6, len(raw))), "punct:"+str(int("." in raw or "," in raw)),
                         "left:"+left, "right:"+right])
            if left == "#cur" or right == "#cur":
                keys.append("money-symbol")
        elif kind(w) == 1:
            if i and tokens[i-1][0] == "#num":
                keys.append("after-num:"+w)
            if i+1 < len(tokens) and tokens[i+1][0] == "#num":
                keys.append("before-num:"+w)
        yield keys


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
                if kind(w) not in ((2,) if numeric else (1, 2)):
                    continue
                for j in range(i, min(len(tokens), i+(1 if numeric else MAX_ITEM))):
                    if not numeric and kind(tokens[j][0]) == 3:
                        break
                    if not numeric and (kind(tokens[j][0]) == 0 or
                                        not any(kind(t[0]) == 1 for t in tokens[i:j+1])):
                        continue
                    if r.text[a:tokens[j][2]] == value:
                        matches.append((i, j))
            return matches[0] if len(matches) == 1 else (-2, -2)
        item, end = match(gold.item, False)
        paid, _ = match(gold.paid, True)
        bill, _ = match(gold.bill, True)
    intent = -1 if r.id.startswith(("V6X", "V6Y")) else LABELS.index(r.label)
    reason = CLASSES.index(r.reason) if getattr(r, "reason", "") in CLASSES else -1
    repeat = 4 if r.id.startswith(("V9P", "V9T", "V10P", "V10T", "V10H")) else 1 if "-" in r.id else 2
    return [intent, r.event, -1 if r.ready is None else r.ready, reason, item, end, paid, bill, repeat]


def role_targets(r, tokens, gold, tags):
    """Reuse exact legacy annotations. Leave ambiguous legacy roles unsupervised."""
    nums = [i for i, (w, _, _) in enumerate(tokens) if w == "#num"]
    targets = [-1]*len(tokens)
    if r.id in tags:
        for i, name in zip(nums, tags[r.id], strict=True):
            targets[i] = ROLES.index(name)
        return targets
    for i in nums:
        _, start, end = tokens[i]
        value = r.text[start:end]
        if not r.event and r.label in ("quote", "denial", "refund", "other_payer", "plan", "question"):
            targets[i] = ROLES.index("other")
        elif gold and gold.event:
            if value in (gold.paid, gold.bill) and sum(r.text[tokens[j][1]:tokens[j][2]] == value for j in nums) == 1:
                targets[i] = ROLES.index("paid" if value == gold.paid else "bill")
            elif len(nums) == 1 and gold.reason in ("rate", "estimate"):
                targets[i] = ROLES.index(gold.reason)
    return targets


def encode(rows, mapping, fit=False, extra=False):
    source = data.annotations() if fit else {}
    tags = data.roles("contrasts") if fit else {}
    if fit and extra:
        tags.update(data.roles("train"))
    lines = [f"{len(mapping)} {len(rows)}"]
    for r in rows:
        tokens = tokenize(r.text)
        if not tokens:
            raise ValueError(f"No input at {r.id}")
        if fit:
            gold = r if isinstance(r, v7_data.Example) else source.get(r.id)
            header = targets(r, tokens, gold)
            roles = role_targets(r, tokens, gold, tags)
        else:
            header = [-2]*8+[1]
            roles = [-1]*len(tokens)
        lines.append(" ".join(map(str, [*header, len(tokens)])))
        for (w, _, _), keys, role in zip(tokens, features(r.text, tokens), roles, strict=True):
            ids = [mapping[k] for k in keys if k in mapping]
            lines.append(" ".join(map(str, [kind(w), role, len(ids), *ids])))
    return ("\n".join(lines)+"\n").encode()


def vocab_path(extra):
    return V10 / ("vocabulary.json" if extra else "control_vocabulary.json")


def model_path(extra, seed):
    return V10 / (("neural" if extra else "control") + f"_{seed}.bin")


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
                       input=encode(rows, mapping, fit=True, extra=extra), check=True)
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
        if len(vector) != 32 + 13*len(tokenize(r.text)):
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
