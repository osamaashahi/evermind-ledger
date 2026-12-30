"""V9 source boundaries, group assignments and training-only labels."""
import csv
from hashlib import sha256
from dataset import ROOT
from v5_data import signatures
import v6_data
import v6b
import v7_data
import v8_data

V9 = ROOT / "V9"


def load(split):
    return v7_data.load(split, V9)


def previous():
    return v8_data.previous() + [r for name in ("blind", "dev", "archive", *v8_data.TRAIN)
                                 for r in v8_data.load(name)]


def development():
    return v8_data.development() | {"publicDev9": load("dev")}


def training(extra=True):
    # Preserve partially annotated examples.  No inference from missing labels.
    rows = v6_data.training() + v6b.pairs()
    rows += [r for name in v7_data.TRAIN for r in v7_data.load(name)] + v8_data.fresh()
    if extra:
        rows += load("train")
    if len({r.id for r in rows}) != len(rows):
        raise ValueError("Duplicate training identifier")
    return rows


def annotations():
    return {r.id: r for r in v7_data.training() if r.event}


def read_csv(path):
    with path.open(encoding="utf-8", newline="") as f:
        return list(csv.DictReader(f))
