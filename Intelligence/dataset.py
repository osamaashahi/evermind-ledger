"""Synthetic data only. Seed families never get split across partitions."""
import csv
from dataclasses import dataclass
from pathlib import Path
import random
import re
import unicodedata

ROOT = Path(__file__).resolve().parent
DATA = ROOT / "Data"
LABELS = ("purchase", "question", "correction", "quote", "plan",
          "other_payer", "refund", "denial", "clarify", "other")
TESTS = ("challenge", "mobile", "everyday", "pairs")
SLOTS = {
    "item": ("oat milk", "pottery clay", "rice", "flatbread", "kiwi fruit", "tissue paper",
             "compost", "lemonade", "dish soap", "wool", "dark chocolate", "yarn", "ink",
             "fuel", "filter coffee", "jasmine tea", "pasta", "olive oil", "dried fruit",
             "paint", "cereal", "wrapping paper", "printer paper", "cat food", "honey",
             "salt", "cocoa", "baking powder", "flour", "cheese", "cooking oil", "chewing gum"),
    "name": ("Lou", "Avery", "Lee", "Robin", "Jae", "Billie", "Kai", "Eli", "Alex", "Zoe",
             "Malik", "Nina", "Toni", "Isa", "Morgan", "Sasha", "Amir", "Rae", "Casey", "Finn"),
    "shop": ("Cedar Street", "Bowline", "Horizon Foods", "Rocket", "Greentree", "Field Market",
             "Grove Corner", "Bridge Mart", "Parasol", "Linden", "Bell Plaza", "Pine Hill",
             "Cloud Nine", "Maple Street", "Rose Arcade", "New Harbour", "Willow", "Sapphire"),
    "count": ("2", "3", "4", "5", "6", "7", "8", "9", "10", "12", "18", "20", "24"),
    "amount": ("3.40", "11.90", "24", "62", "7.60", "54", "23", "14.25", "19", "44",
               "31.80", "120", "8.75", "280", "680", "1,200", "19,50", "32.95", "36",
               "140", "210", "475", "5.80", "29", "125", "9.95", "45.50", "26", "12.60")
}


@dataclass(frozen=True)
class Row:
    id: str
    label: str
    text: str


def read(name):
    with (DATA / (name + ".csv")).open(encoding="utf-8", newline="") as f:
        table = csv.DictReader(f)
        if table.fieldnames != ["id", "label", "text"]:
            raise ValueError(name)
        rows = [Row(**row) for row in table]
    if {r.label for r in rows} != set(LABELS):
        raise ValueError(f"{name}: unexpected or missing labels")
    for r in rows:
        if not re.fullmatch(r"[A-Z][0-9]{3}", r.id) or not r.text.strip() or not r.text.isprintable():
            raise ValueError(f"{name}: invalid row {r.id}")
    return rows


def canonical(text):
    # Ignore case, spacing and punctuation for matching text across sources.
    return " ".join(re.findall(r"\w+", unicodedata.normalize("NFC", text).casefold()))


def check_disjoint(*groups):
    seen, ids = {}, set()
    for group in groups:
        for row in group:
            key = canonical(row.text)
            if row.id in ids or not key or key in seen:
                raise ValueError(f"Duplicate {row.id} / {seen.get(key, row.id)}")
            ids.add(row.id)
            seen[key] = row.id


def expand(seeds, variants=6):
    """Generate on demand, never by duplicating rows of the test corpus."""
    examples = []
    for seed in seeds:
        slots = re.findall(r"\{(\w+)\}", seed.text)
        literal = re.sub(r"\{\w+\}", "", seed.text)
        if not slots or set(slots) - SLOTS.keys() or "{" in literal or "}" in literal:
            raise ValueError(seed.id)
        rng = random.Random("evermind-v1-" + seed.id)
        columns = {slot: rng.sample(values, variants) for slot, values in SLOTS.items()}
        for i in range(variants):
            used = set()

            def fill(match):
                key = match[1]
                value = columns[key][i]
                if value in used:
                    value = rng.choice([v for v in SLOTS[key] if v not in used])
                used.add(value)
                return value

            text = re.sub(r"\{(\w+)\}", fill, seed.text)
            examples.append(Row(f"{seed.id}-{i + 1}", seed.label, text))
    return examples


def training():
    seeds = read("language") + read("contrasts") + read("phrasing")
    check_disjoint(seeds)
    return expand(seeds)


def regression():
    # Only the binary routing target is comparable across both test suites.
    source = (ROOT.parent / "EvermindTests/ExpenseCorpus.swift").read_text(encoding="utf-8")
    rows = re.findall(r'^        \.init\("([^"\\]+)", \.(\w+)', source, re.M)
    if len(rows) != 144:
        raise ValueError("Review the Swift corpus format before running the experiment.")
    purchases = {"shorthand", "prose", "multiple", "incomplete", "longform"}
    return [Row(f"R{i:03}", "purchase" if kind in purchases else "hold", text)
            for i, (text, kind) in enumerate(rows, 1)]


def audit():
    train, valid = training(), read("validation")
    tests = {name: read(name) for name in TESTS}
    if len(train) != 4860 or len(valid) != 200 or list(map(len, tests.values())) != [240, 260, 260, 260]:
        raise ValueError("Unexpected dataset sizes")
    pairs = tests["pairs"]
    for i in range(0, len(pairs), 2):
        if sum(r.label == "purchase" for r in pairs[i:i+2]) != 1:
            raise ValueError(f"Invalid pair {i // 2 + 1}")
    check_disjoint(train, valid, *tests.values(), regression())
    return train, valid, tests


if __name__ == "__main__":
    train, valid, tests = audit()
    print("Training", len(train), "validation", len(valid), "challenges", sum(map(len, tests.values())))
