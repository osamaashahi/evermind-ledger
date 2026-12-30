"""Named train/development inputs and separate audits for the fourth experiment."""
import csv
import hashlib
import re

from dataset import LABELS, ROOT, Row, TESTS, read
from v2_data import distinct, test_data
from v3_data import ARCHIVES, V3, audit as audit_v3, fit_inputs, load as prior

V4 = ROOT / "V4"
GROUPS = ("language", "short", "spoken")
MODEL = V4 / "model.json"
FOLLOWUP = V4 / "model-b.json"
SUPPLEMENT = ("referents", "payers")


def load(name):
    with (V4 / f"{name}.csv").open(encoding="utf-8", newline="") as f:
        reader = csv.DictReader(f)
        if reader.fieldnames != ["id", "label", "text"]:
            raise ValueError(f"Bad header in {name}")
        rows = [Row(**row) for row in reader]
    if not rows or any(r.label not in LABELS or not r.text.strip() or not r.text.isprintable()
                       or not re.fullmatch(r"[A-Z]\w+", r.id) for r in rows):
        raise ValueError(f"Bad row in {name}")
    return rows


def additions(groups=GROUPS):
    pairs = []
    for group in groups:
        items = load(group)
        if len(items) % 2:
            raise ValueError(f"Unpaired message in {group}")
        for yes, no in zip(items[::2], items[1::2], strict=True):
            if (yes.label != "purchase" or no.label == "purchase" or not yes.id.endswith("P")
                    or yes.id[:-1] + "N" != no.id):
                raise ValueError(f"Broken pair {yes.id}")
        pairs.extend(items)
    return pairs


def training_sets():
    old, recent, development, public, pairs = fit_inputs()
    new = additions()
    supplemental = load("development")
    distinct(old + recent + development + public + pairs, new + supplemental)
    return old, recent + public + pairs, new, {"original": development, "extra": supplemental}


def prior_tests():
    return test_data() | {name: prior(name) for name in ("heldout", *ARCHIVES)}


def evaluation_sets(followup=False):
    groups = prior_tests()
    groups["blind"] = load("blind")
    if followup:
        groups["followup"] = load("followup")
    return groups


def breakdown():
    return {name: read(name) for name in TESTS}


def fingerprint(rows):
    encoded = "".join(f"{r.id}\t{r.label}\t{r.text}\n" for r in rows).encode("utf-8")
    return hashlib.sha256(encoded).hexdigest()


def audit(followup=False):
    audit_v3()
    old, recent, new, dev = training_sets()
    groups = evaluation_sets()
    if sum(breakdown().values(), []) != groups["previous"]:
        raise ValueError("Original subgroups changed")
    original = old + recent + dev["original"] + sum((v for k, v in groups.items() if k != "blind"), [])
    added = new + dev["extra"] + groups["blind"]
    distinct(original, added)
    # Pin the texts, labels and order of both snapshots, including the old Swift fixtures.
    if fingerprint(original) != "4fa8aa67559e2b624c3d7d4bbcd688285b048cdfd9b03e69eecd516d0469f5cf":
        raise ValueError("Prior data changed from the V3 comparison")
    if fingerprint(added) != "252f2ce2fc39e93d84b748052fd580e110ddc745ce6700491cb8d101f66397c4":
        raise ValueError("V4 data changed after development")
    if followup:
        extra = additions(SUPPLEMENT)
        groups["followup"] = load("followup")
        distinct(original + added, extra + groups["followup"])
        if fingerprint(extra + groups["followup"]) != "65daf3966d51f142d70ebb33b592acb28513e4c08b8256958a80b22d9f788ab8":
            raise ValueError("Follow-up data changed")
        new += extra
    return dict(original=len(old) + len(recent), additions=len(new),
                development={k: len(rows) for k, rows in dev.items()},
                evaluation={k: len(rows) for k, rows in groups.items()})


if __name__ == "__main__":
    print(audit(followup=True))
