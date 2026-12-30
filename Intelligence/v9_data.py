"""V9 source boundaries, group assignments and training-only labels."""
import csv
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
    rows += [r for name in v7_data.TRAIN for r in v7_data.load(name)] + v8_data.fresh() + load("contrasts")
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


def partition(group):
    n = int(group[:8], 16) % 100
    return "train" if n < 65 else "dev" if n < 80 else "public"


def audit():
    from V9.verify_sources import verify
    v8_data.audit()
    verify(V9)
    old = previous()
    seen = [set(g) for g in zip(*(signatures(r.text) for r in old))]
    ids = {r.id for r in old}
    assignments = {c["id"]: partition(c["author_group"]) for c in read_csv(V9 / "credits.csv")}
    report = {}
    for split in ("blind", "train", "dev", "public", "contrasts"):
        rows = load(split)
        for r in rows:
            if r.id in ids or assignments.get(r.id) != (None if split in ("blind", "contrasts") else split):
                raise ValueError(f"Unexpected row or partition at {r.id}")
            ids.add(r.id)
            for s, bucket in zip(signatures(r.text), seen, strict=True):
                if s in bucket:
                    raise ValueError(f"Repeated input {r.id}")
                bucket.add(s)
        report[split] = dict(rows=len(rows), events=sum(r.event for r in rows),
                             ready=sum(r.ready for r in rows))
    return report


if __name__ == "__main__":
    print(audit())
