"""Disjoint V6 partitions and partial supervision for the two new decisions."""
from collections import Counter
import csv
from dataclasses import dataclass
from hashlib import sha256
import re

from dataset import LABELS, ROOT, Row
import v5_data

V6 = ROOT / "V6"
TRAIN = ("reports", "entries", "dialogue")
SPLITS = ("blind", "dev", *TRAIN)


@dataclass(frozen=True)
class Example(Row):
    event: int
    ready: int | None


def read(name):
    with (V6 / (name + ".csv")).open(encoding="utf-8", newline="") as handle:
        reader = csv.DictReader(handle)
        if reader.fieldnames != ["id", "label", "event", "ready", "text"]:
            raise ValueError("Wrong column order")
        rows = [Example(r["id"], r["label"], r["text"], int(r["event"]), int(r["ready"])) for r in reader]
    for r in rows:
        if (not re.fullmatch(r"V6[A-Z][0-9]{4}", r.id) or not r.text.strip() or not r.text.isprintable()
                or r.label not in LABELS or not 0 <= r.ready <= r.event <= 1
                or (r.label != "purchase" and r.ready) or (r.label == "purchase" and not r.event)
                or (r.label not in {"purchase", "clarify"} and r.event)):
            raise ValueError(f"Inconsistent task labels at {r.id}")
    if not rows:
        raise ValueError("Empty input")
    return rows


def legacy():
    return v5_data.training_rows() + v5_data.specialist_pairs(True)


def intent_rows():
    return legacy() + [r for k in TRAIN for r in read(k)]


def development():
    return v5_data.development() | {"layeredDev": read("dev")}


def family(r):
    return r.id.split("-")[0]


def training():
    with (V6 / "annotations.csv").open(encoding="utf-8", newline="") as stream:
        reader = csv.DictReader(stream)
        if reader.fieldnames != ["id", "event", "ready", "sha256"]:
            raise ValueError("Invalid annotation file")
        annotations = {}
        for a in reader:
            if a["id"] in annotations:
                raise ValueError("Repeated annotation")
            annotations[a["id"]] = (int(a["event"]), int(a["ready"]), a["sha256"])
    output = []
    matched = set()
    for row in legacy():
        event = int(row.label == "purchase")
        ready = None if event else 0
        key = family(row)
        if key in annotations:
            event, ready, digest = annotations[key]
            if (row.label not in ("purchase", "clarify") or not 0 <= ready <= event <= 1
                    or (row.label == "clarify" and ready) or (row.label == "purchase" and not event)):
                raise ValueError(f"Bad annotations at {key}")
            if key not in matched and sha256(row.text.encode()).hexdigest() != digest:
                raise ValueError(f"Changed source text at {key}")
            matched.add(key)
        elif row.label == "clarify":
            raise ValueError(f"Missing event annotation at {key}")
        output.append(Example(row.id, row.label, row.text, event, ready))
    if matched != annotations.keys():
        raise ValueError("Extra annotation")
    return output + [r for k in TRAIN for r in read(k)]


def earlier():
    return legacy() + sum(v5_data.development().values(), []) + sum(v5_data.tests().values(), [])


def audit():
    v5_data.audit()
    prior = earlier()
    ids = {r.id for r in prior}
    seen = [set(v) for v in zip(*(v5_data.signatures(r.text) for r in prior))]
    report = {}
    for split in SPLITS:
        rows = read(split)
        report[split] = dict(rows=len(rows), event=sum(r.event for r in rows), ready=sum(r.ready for r in rows),
                             labels=Counter(r.label for r in rows))
        for r in rows:
            if r.id in ids:
                raise ValueError(f"Repeated ID {r.id}")
            ids.add(r.id)
            for key, used in zip(v5_data.signatures(r.text), seen, strict=True):
                if key in used:
                    raise ValueError(f"Overlapping text at {r.id}")
                used.add(key)
    return report


if __name__ == "__main__":
    print(audit())
