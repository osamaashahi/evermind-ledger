"""V2's only training inputs are the named training files below."""
import csv
import re

from dataset import LABELS, ROOT, Row, audit, canonical, check_disjoint, read, regression, training
from model import tokens

V2 = ROOT / "V2"
SOURCES = {"voices": "A", "contrasts": "K", "everyday": "N", "clinc_train": "H", "edges": "X",
           "development": "D", "fresh": "B", "clinc_test": "J"}


def load(name):
    with (V2 / (name + ".csv")).open(encoding="utf-8", newline="") as stream:
        data = csv.DictReader(stream)
        if data.fieldnames != ["id", "label", "text"]:
            raise ValueError(name)
        rows = [Row(**row) for row in data]
    for row in rows:
        if (not re.fullmatch(SOURCES[name] + r"[0-9]+", row.id) or row.label not in LABELS
                or not row.text.isprintable() or not canonical(row.text)):
            raise ValueError(f"Invalid {name} row {row.id}")
    return rows


def distinct(previous, added):
    # Earlier fixtures contain valid repeated shapes, e.g. two different bare prices.
    # Require all new examples to add distinct token sequences.
    check_disjoint(previous, added)
    seen = {tuple(tokens(r.text)) for r in previous}
    for r in added:
        key = tuple(tokens(r.text))
        if key in seen:
            raise ValueError(f"Normalized overlap at {r.id}")
        seen.add(key)


def fit_data():
    old = training()
    valid = read("validation")
    new = load("voices") + load("contrasts") + load("everyday") + load("clinc_train") + load("edges")
    extra = load("development")
    distinct(old + valid, new + extra)
    return old, new, valid + extra


def test_data():
    train, valid, sets = audit()
    original = regression()
    added = {key: load(key) for key in SOURCES}
    distinct(train + valid + sum(sets.values(), original), sum(added.values(), []))
    pairs = added["contrasts"]
    for i in range(0, len(pairs), 2):
        a, b = pairs[i:i+2]
        if int(a.id[1:]) + 1 != int(b.id[1:]) or (a.label == "purchase") == (b.label == "purchase"):
            raise ValueError(f"Unpaired contrast {a.id}")
    return {"fresh": added["fresh"], "previous": sum(sets.values(), []),
            "regression": original, "public": added["clinc_test"]}


if __name__ == "__main__":
    print("Train and development", list(map(len, fit_data())))
    print("Tests", {k: len(v) for k, v in test_data().items()})
