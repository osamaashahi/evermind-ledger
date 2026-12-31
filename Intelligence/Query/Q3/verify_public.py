"""Verify the public question test and optionally cross-check its complete source."""
import csv
import hashlib
import json
from pathlib import Path
import sys


HERE = Path(__file__).resolve().parent
SOURCE = "36923c3705a59e08fe9c3883d8bc2dd966ef93e22cb78ac41171782a698d56e0"
PUBLIC = "bea7293226b91bd1aa09724f8e0146026676d7abdd7d84a9477f4175a4342ffb"
TRACE = "f6c9f2f2b6f7a8d6590ba215f5fca20974e033dca5c5dac4e810dec76f076f1d"


def checked(path, digest):
    contents = path.read_bytes()
    if hashlib.sha256(contents).hexdigest() != digest:
        raise ValueError(f"Unexpected content in {path}")
    return contents.decode("utf-8")


def verify(source=None):
    rows = checked(HERE / "Public.tsv", PUBLIC).splitlines()
    records = list(csv.DictReader(checked(HERE / "trace.tsv", TRACE).splitlines(), delimiter="\t"))
    if len(rows) != 150 or len(records) != 150:
        raise ValueError("Incomplete public question set")
    entries = []
    for row, ref in zip(rows, records, strict=True):
        uid, text, operation, items, window, items2, window2 = row.split("\t")
        split = ref["split"]
        index = int(ref["zero_based_index"])
        expected = "clarify" if operation == "clarify" else ref["decision"]
        if (uid != f"clinc_{split}_{index}" or uid != ref["id"] or operation != expected
                or hashlib.sha256(text.encode()).hexdigest() != ref["sha256_utf8"]):
            raise ValueError(f"Invalid provenance for {uid}")
        entries.append((split, index, text))
    if source is not None:
        full = json.loads(checked(source, SOURCE))
        original = [(split, i, text) for split in ("train", "val", "test")
                    for i, (text, intent) in enumerate(full[split]) if intent == "spending_history"]
        if entries != original:
            raise ValueError("Public set differs from the complete spending_history intent")
    print("Verified all 150 public questions" + (" against upstream" if source else " and the trace"))


if __name__ == "__main__":
    verify(Path(sys.argv[1]) if len(sys.argv) > 1 else None)
