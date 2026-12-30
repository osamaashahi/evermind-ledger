"""Stratify writing tasks by purpose. Never open a test partition while fitting."""
from collections import Counter
import csv
import re

from dataset import LABELS, ROOT, Row, canonical
from model import tokens
from v4_data import audit as prior_audit, evaluation_sets, training_sets
from v5_folds import training_rows

V5 = ROOT / "V5"
WRITERS = ("clauses", "compact", "spoken")
ADDITIONAL = ("quantities", "mixtures", "settlement")


def load(name):
    with (V5 / (name + ".csv")).open(encoding="utf-8", newline="") as stream:
        source = csv.DictReader(stream)
        if source.fieldnames != ["id", "label", "text"]:
            raise ValueError(f"Invalid header for {name}")
        rows = [Row(**record) for record in source]
    if not rows or any(r.label not in LABELS or not r.text.strip() or not r.text.isprintable()
                       or not re.fullmatch(r"V5[A-Z]\d+[PN]?", r.id) for r in rows):
        raise ValueError(f"Invalid {name} input")
    return rows


def signatures(text):
    masked = re.sub(r"\d+(?:[.,]\d+)*", " 0 ", text)
    return canonical(text), tuple(tokens(text)), canonical(masked)


def specialist_pairs(expanded=False):
    pairs = []
    for name in WRITERS + (ADDITIONAL if expanded else ()):
        rows = load(name)
        for a, b in zip(rows[::2], rows[1::2], strict=True):
            if (a.label != "purchase" or b.label == "purchase" or not a.id.endswith("P")
                    or a.id[:-1] + "N" != b.id):
                raise ValueError(f"Invalid pair {a.id}")
        pairs.extend(rows)
    return pairs


def development():
    return training_sets()[-1] | {"validation": load("validation")}


def tests():
    return evaluation_sets(True) | {"unseen": load("unseen")}


def audit():
    prior_audit(True)
    old, recent, a, dev = training_sets()
    base = training_rows()
    if base[:len(old + recent + a)] != old + recent + a:
        raise ValueError("Inconsistent original training set")
    previous = base + sum(dev.values(), []) + sum(evaluation_sets(True).values(), [])
    ids = {r.id for r in previous}
    seen = [set(keys) for keys in zip(*(signatures(r.text) for r in previous))]
    stats = {}
    for k in ("unseen", "validation", *WRITERS, *ADDITIONAL):
        rows = load(k)
        stats[k] = dict(Counter(r.label for r in rows))
        for row in rows:
            keys = signatures(row.text)
            if row.id in ids or any(key in group for key, group in zip(keys, seen, strict=True)):
                raise ValueError(f"Repeated V5 input at {row.id}")
            ids.add(row.id)
            for key, group in zip(keys, seen, strict=True):
                group.add(key)
    return dict(training=len(base), supplement=len(specialist_pairs(True)), labels=stats)


if __name__ == "__main__":
    print(audit())
