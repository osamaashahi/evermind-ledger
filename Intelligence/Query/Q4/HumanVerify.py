"""Check the local MultiDoGO extract or compare it with a pinned source file."""

from collections import Counter
import csv
from hashlib import sha256
from pathlib import Path
import re
import sys
import unicodedata


HERE = Path(__file__).resolve().parent
SOURCE = "52d36794c3c9c49b67444c193a6324ad32bfb46e3550b15e95b35ec31e9a9d3c"
EXTRACT = "f392a8b761055962ac2a92d87c9170fe518c15be206fa887b14cd154d8a172c1"
LICENSE = "000a9b7bc8af5b0469e82415ab8d4a0f18a4a36ee291895922a3404e07b3910d"


def check(path, expected):
    if sha256(path.read_bytes()).hexdigest() != expected:
        raise ValueError(f"Unexpected contents in {path.name}")


def read_pairs():
    path = HERE / "Human.tsv"
    check(path, EXTRACT)
    check(HERE / "HumanLicense.txt", LICENSE)
    notice, *rows = path.read_text(encoding="utf-8").splitlines()
    if not notice.startswith("# Modified extract") or len(rows) != 100:
        raise ValueError("Invalid MultiDoGO extract or missing change notice")
    seen = set()
    pairs = {}
    for i, row in enumerate(rows):
        key, text, *labels = row.split("\t")
        match = re.fullmatch(r"md(\d{4})_(\d{2})", key)
        if not match or labels != ["clarify", "-", "-", "-", "-"]:
            raise ValueError(f"Invalid label or ID at turn {i}")
        normalized = tuple(re.findall(r"\w+", unicodedata.normalize("NFKC", text).casefold()))
        if not normalized or normalized in seen:
            raise ValueError(f"Duplicate or missing text at turn {i}")
        seen.add(normalized)
        chat, first = map(int, match.groups())
        if i % 2 == 0:
            if chat in pairs:
                raise ValueError("Repeated dialogue")
            pairs[chat] = (first, [text])
        else:
            if chat != next(reversed(pairs)) or first != pairs[chat][0]:
                raise ValueError("Broken pair")
            pairs[chat][1].append(text)
    return pairs


def verify_source(path, pairs):
    check(path, SOURCE)
    conversations = {}
    retained = {}
    # Despite its suffix the pinned source is comma-separated, with CSV quoting.
    with path.open(newline="", encoding="utf-8") as stream:
        for row in csv.DictReader(stream):
            chat = conversations.setdefault(row["conversationId"], len(conversations))
            if chat in pairs and row["authorRole"] == "customer":
                retained.setdefault(chat, []).append((int(row["turnNumber"]), row["utterance"]))
    gaps = Counter()
    for chat, (first, expected) in pairs.items():
        selected = retained[chat][first:first+2]
        if [text for _, text in selected] != expected:
            raise ValueError(f"Customer wording or sequence changed in dialogue {chat}")
        gaps[selected[1][0] - selected[0][0] - 1] += 1
    if len(conversations) != 8832 or gaps != {0: 20, 1: 26, 2: 4}:
        raise ValueError("Unexpected source structure")


if __name__ == "__main__":
    if len(sys.argv) > 2:
        raise SystemExit("Usage: python3 -BS HumanVerify.py [original-finance.tsv]")
    pairs = read_pairs()
    if len(sys.argv) == 2:
        verify_source(Path(sys.argv[1]), pairs)
        print("Verified customer roles, order and wording against pinned MultiDoGO finance")
    print(f"Verified {len(pairs)} linked customer pairs and CDLA license")
