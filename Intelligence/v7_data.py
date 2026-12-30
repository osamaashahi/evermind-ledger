"""Source-preserving V7 spans and strict separation of training and evaluation."""
from collections import Counter
import csv
from dataclasses import dataclass
from hashlib import sha256
from pathlib import Path
import re

import dataset
from dataset import LABELS, ROOT
import v5_data
import v6_data
import v6b

V7 = ROOT / "V7"
TRAIN = ("payments", "shares", "context", "roles")
REASONS = ("none", "clear", "missing_item", "missing_price", "estimate", "share", "rate", "mixed")
FIELDS = ("item", "paid", "bill")
NUM = re.compile(r"\d+(?:[.,]\d+)*")
TOK = re.compile(r"[^\W\d_]+(?:['’\-][^\W\d_]+)*|\d+(?:[.,]\d+)*|[^\s]")


@dataclass(frozen=True)
class Example(v6_data.Example):
    item: str
    paid: str
    bill: str
    reason: str

    def fields(self):
        return {k: getattr(self, k) for k in FIELDS}


def check_fields(text, fields, key):
    nums = NUM.findall(text)
    for name, value in fields.items():
        if value and (value not in text if name == "item" else value not in nums):
            raise ValueError(f"{key} has ungrounded {name}")
    if fields["paid"] and fields["paid"] == fields["bill"]:
        raise ValueError(f"Duplicated bill and payment in {key}")


def load(split, directory=V7):
    with (directory / (split + ".csv")).open(encoding="utf-8", newline="") as f:
        table = csv.DictReader(f)
        if table.fieldnames != ["id", "label", "event", "ready", *FIELDS, "reason", "text"]:
            raise ValueError("Unexpected field order")
        rows = [Example(d["id"], d["label"], d["text"], int(d["event"]), int(d["ready"]),
                        d["item"], d["paid"], d["bill"], d["reason"]) for d in table]
    if not rows:
        raise ValueError("Empty data")
    for r in rows:
        if (not re.fullmatch(re.escape(directory.name) + "[A-Z][0-9]{4}", r.id) or not r.text.strip() or not r.text.isprintable()
                or r.label not in LABELS or r.reason not in REASONS or not 0 <= r.ready <= r.event <= 1
                or (r.label == "purchase" and not r.event)
                or (r.event and r.label not in ("purchase", "clarify"))
                or bool(r.event) != (r.reason != "none") or bool(r.ready) != (r.reason == "clear")
                or (not r.event and any(r.fields().values()))
                or (r.ready and (not r.item or not r.paid or r.bill or len(NUM.findall(r.text)) != 1))
                or (r.reason in ("estimate", "rate", "missing_price") and r.paid)
                or (r.reason == "missing_item" and r.item)):
            raise ValueError(f"Invalid {directory.name} example {r.id}")
        check_fields(r.text, r.fields(), r.id)
    return rows


def labeled(rows, filename):
    """Retain annotations as source offsets, without copying licensed text."""
    index = {r.id: r for r in rows}
    examples = []
    seen = set()
    with (V7 / filename).open(encoding="utf-8", newline="") as f:
        for record in csv.DictReader(f):
            row = index[record["id"]]
            if row.id in seen or sha256(row.text.encode()).hexdigest() != record["sha256"]:
                raise ValueError(f"Changed source at {row.id}")
            seen.add(row.id)
            spans = {}
            for key in FIELDS:
                value = record[key]
                if value:
                    start, end = map(int, value.split(":"))
                    if not 0 <= start < end <= len(row.text):
                        raise ValueError(f"Invalid interval at {row.id}")
                    if key != "item" and not any(m.span() == (start, end) for m in NUM.finditer(row.text)):
                        raise ValueError(f"Partial number at {row.id}")
                    spans[key] = row.text[start:end]
                else:
                    spans[key] = ""
            check_fields(row.text, spans, row.id)
            examples.append(Example(row.id, row.label, row.text, 1, getattr(row, "ready", None),
                                    **spans, reason=""))
    return examples


def slot_training():
    """Recover single-item targets from the V1 generator without using test labels."""
    seeds = dataset.read("language") + dataset.read("contrasts") + dataset.read("phrasing")
    for seed in seeds:
        slots = re.findall(r"\{(\w+)\}", seed.text)
        item = "item" if "item" in slots else "shop"
        if seed.label != "purchase" or slots.count(item) != 1 or slots.count("amount") > 1:
            continue
        chunks = re.split(r"(\{\w+\})", seed.text)
        pattern = "".join("(" + "|".join(map(re.escape, dataset.SLOTS[x[1:-1]])) + ")"
                          if x.startswith("{") else re.escape(x) for x in chunks)
        for row in dataset.expand([seed]):
            values = dict(zip(slots, re.fullmatch(pattern, row.text).groups(), strict=True))
            paid = values.get("amount", "")
            yield Example(row.id, row.label, row.text, 1, None, values[item], paid, "", "")


def training():
    base = v6_data.training() + v6b.pairs()
    annotated = labeled(base, "training_offsets.csv")
    return list(slot_training()) + annotated + [r for name in TRAIN for r in load(name)]


def development():
    return v6_data.development() | {"dev7": load("dev")}


def audit():
    v6_data.audit()
    v6b.audit()
    old = v6_data.earlier() + v6_data.training() + v6b.pairs()
    old.extend(sum((v6_data.read(k) for k in ("dev", "blind", "followup")), []))
    seen = [set(g) for g in zip(*(v5_data.signatures(r.text) for r in old))]
    ids = {r.id for r in old}
    report = {}
    for name in ("blind", "dev", *TRAIN):
        rows = load(name)
        report[name] = dict(rows=len(rows), events=sum(r.event for r in rows), ready=sum(r.ready for r in rows),
                            reasons=Counter(r.reason for r in rows))
        for r in rows:
            if r.id in ids:
                raise ValueError(f"Duplicate ID at {r.id}")
            ids.add(r.id)
            for s, group in zip(v5_data.signatures(r.text), seen, strict=True):
                if s in group:
                    raise ValueError(f"Duplicate V7 input {r.id}")
                group.add(s)
    return report


if __name__ == "__main__":
    print(audit())
