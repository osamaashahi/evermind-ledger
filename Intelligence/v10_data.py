"""V10 partition boundaries and training supervision. No credit fields enter the models."""
from dataset import ROOT
from v5_data import signatures
import v7_data
import v9_data
from v9_data import read_csv, partition, annotations

V10 = ROOT / "V10"
ROLES = ("paid", "bill", "quantity", "time", "identifier", "rate", "estimate", "other")


def load(split):
    return v7_data.load(split, V10)


def roles(split):
    rows = load(split)
    records = read_csv(V10 / (split + "_roles.csv"))
    tags = {}
    for r, record in zip(rows, records, strict=True):
        labels = record["roles"].split()
        nums = v7_data.NUM.findall(r.text)
        if (record["id"] != r.id or len(labels) != len(nums) or set(labels)-set(ROLES)):
            raise ValueError(f"Invalid numerical annotations at {r.id}")
        for field in ("paid", "bill"):
            assigned = [n for n, label in zip(nums, labels, strict=True) if label == field]
            expected = getattr(r, field)
            if assigned != ([expected] if expected else []):
                raise ValueError(f"Disagreement at {r.id} for {field}")
        tags[r.id] = labels
    return tags


def training(extra=True):
    rows = v9_data.training() + load("contrasts")
    return rows + (load("train") if extra else [])


def development():
    return v9_data.development() | {"publicDev10": load("dev")}


def previous():
    return v9_data.previous() + [r for name in ("blind", "train", "dev", "public", "contrasts")
                                for r in v9_data.load(name)]


def seen_before():
    old = previous()
    return {r.id for r in old}, [set(g) for g in zip(*(signatures(r.text) for r in old))]


def insert(ids, buckets, key, text):
    sig = signatures(text)
    if key in ids or any(s in seen for s, seen in zip(sig, buckets, strict=True)):
        return False
    ids.add(key)
    for s, seen in zip(sig, buckets, strict=True):
        seen.add(s)
    return True
