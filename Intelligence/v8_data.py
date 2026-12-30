"""Partition control for V8. Neither labels nor identifiers are prediction features."""
from collections import Counter
from hashlib import sha256

from dataset import ROOT
from v5_data import signatures
import v6_data
import v6b
import v7_data

V8 = ROOT / "V8"
TRAIN = ("entities", "actions", "amounts")
FOLDS = 3


def load(name):
    return v7_data.load(name, V8)


def previous():
    old = v6_data.earlier() + v6_data.training() + v6b.pairs()
    old.extend(sum((v6_data.read(k) for k in ("dev", "blind", "followup")), []))
    return old + [r for split in ("blind", "dev", *v7_data.TRAIN) for r in v7_data.load(split)]


def development():
    return v7_data.development() | {"dev8": load("dev")}


def fresh():
    return [row for name in TRAIN for row in load(name)]


def fold(row):
    # Keep generated slot families and the two sides of V6B contrasts together.
    key = v6_data.family(row)
    if key.startswith(("V6X", "V6Y")):
        key = key[:-1]
    return int.from_bytes(sha256(key.encode()).digest()[:4], "big") % FOLDS


def audit():
    v7_data.audit()
    old = previous()
    seen = [set(g) for g in zip(*(signatures(r.text) for r in old))]
    ids = {r.id for r in old}
    report = {}
    for name in ("blind", "dev", "archive", *TRAIN):
        rows = load(name)
        for r in rows:
            if r.id in ids:
                raise ValueError(f"Repeated id {r.id}")
            ids.add(r.id)
            for s, bucket in zip(signatures(r.text), seen, strict=True):
                if s in bucket:
                    raise ValueError(f"Repeated input {r.id}")
                bucket.add(s)
        report[name] = dict(rows=len(rows), events=sum(r.event for r in rows), ready=sum(r.ready for r in rows),
                            reasons=Counter(r.reason for r in rows))
    return report


if __name__ == "__main__":
    print(audit())
