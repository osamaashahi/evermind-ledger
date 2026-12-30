"""Train the V11 joint transaction model with a shared contextual encoder."""
import argparse
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from train import packed, publish
import v7_data
from v7_spans import tokenize
import v10_data
from v10_network import features, kind, targets, role_targets, vocab
import v11_data as data
from v11_data import V11

SEEDS = (1103, 1123)
EPOCHS = 15
NET = V11 / "network.cpp"
GLOBAL, LOCAL = 35, 25


def compile_net(path):
    subprocess.run(["g++", "-std=c++17", "-O3", "-ffp-contract=off", "-Wall", "-Wextra", "-pedantic",
                    str(NET), "-o", str(path)], check=True)
    subprocess.run([str(path), "check"], check=True)


def encode(rows, mapping, fit=False):
    source = v10_data.annotations() if fit else {}
    tags = v10_data.roles("contrasts") if fit else {}
    if fit:
        tags.update(v10_data.roles("train"))
    lines = [f"{len(mapping)} {len(rows)}"]
    for r in rows:
        tokens = tokenize(r.text)
        if not tokens:
            raise ValueError(f"No input at {r.id}")
        if fit:
            gold = r if isinstance(r, v7_data.Example) else source.get(r.id)
            header = targets(r, tokens, gold)
            if r.id.startswith("V11"):
                header[-1] = 4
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
    return V11 / ("vocabulary.json" if extra else "control_vocabulary.json")


def model_path(extra, seed):
    return V11 / (("neural" if extra else "control") + f"_{seed}.bin")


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
        if len(vector) != GLOBAL + LOCAL*len(tokenize(r.text)):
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
