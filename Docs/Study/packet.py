"""Check the study templates or produce one private, unfilled writer handout."""

import argparse
import csv
import re
import secrets
from collections import Counter
from decimal import Decimal
from pathlib import Path


ROOT = Path(__file__).resolve().parent
MONEY = re.compile(r"\b\d+(?:\.\d{2})?\b")
EFFECTS = {
    "purchase": {"verify_purchase", "ask_price"},
    "question": {"query_history"},
    "correction": {"confirm_edit"},
    "plan": {"no_change"},
    "quote": {"no_change"},
    "other_payer": {"no_change"},
    "refund": {"review_refund"},
    "denial": {"no_change"},
    "clarify": {"ask_details"},
    "other": {"no_change"},
}


def load_csv(name):
    with (ROOT / name).open(encoding="utf-8-sig", newline="") as file:
        reader = csv.DictReader(file)
        rows = list(reader)
        if any(None in row or None in row.values() for row in rows):
            raise ValueError(f"Wrong number of fields in {name}")
        return rows


def decks():
    cards = load_csv("participant/Cards.csv")
    key = load_csv("private/Key.csv")
    ids = {f"C{i:02d}" for i in range(1, 81)}
    for rows in (cards, key):
        if len(rows) != len(ids) or {r["card_id"] for r in rows} != ids:
            raise ValueError("Expected each card C01 to C80 once in both files")
    facts = {r["card_id"]: r["facts"] for r in cards}
    if len(set(facts.values())) != len(ids) or not all(facts.values()):
        raise ValueError("Missing or repeated facts")
    result = {name: [] for name in "ABCDEFGH"}
    for row in key:
        cid = row["card_id"]
        intent = row["expected_intent"]
        if row["expected_effect"] not in EFFECTS[intent]:
            raise ValueError(f"Check intent and effect on {cid}")
        if "|".join(MONEY.findall(facts[cid])) != row["amount"]:
            raise ValueError(f"Check prices on {cid}")
        result[row["deck"]].append((cid, facts[cid]))
    for name, deck in result.items():
        counts = Counter(r["expected_intent"] for r in key if r["deck"] == name)
        if len(deck) != 10 or counts["purchase"] != 5:
            raise ValueError(f"Check balance in deck {name}")
    for pair in ("AB", "CD", "EF", "GH"):
        if {r["expected_intent"] for r in key if r["deck"] in pair} != EFFECTS.keys():
            raise ValueError(f"Check intent coverage in decks {pair}")
    return result


def handout(deck, code):
    template = (ROOT / "participant/Instructions.md").read_text(encoding="utf-8")
    parts = [template.replace("[WRITER_CODE]", code).rstrip(), "## Your cards"]
    rng = secrets.SystemRandom()
    modes = ["type"] * 5 + ["dictate"] * 5
    rng.shuffle(modes)
    for (cid, facts), mode in zip(rng.sample(deck, len(deck)), modes):
        # All quantities use words. Applying one offset preserves price differences.
        offset = rng.randint(0, 3)
        facts = MONEY.sub(lambda m: str(Decimal(m.group()) + offset), facts)
        parts.append(
            f"### {cid} — suggested input · {mode}\n\n{facts}\n\n"
            "Used [ ] type   [ ] dictate\n\nMessage __________________________________"
        )
    return "\n\n".join(parts) + "\n"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("action", choices=["check", "prepare"])
    parser.add_argument("deck", nargs="?", choices=list("ABCDEFGH"))
    args = parser.parse_args()
    if (args.action == "prepare") != bool(args.deck):
        parser.error("Use check alone, or prepare followed by A through H")
    all_decks = decks()
    if args.action == "check":
        print("80 cards matched to key. Eight balanced decks. All four pairs cover all 10 intents.")
        return
    code = "W" + secrets.token_hex(6).upper()
    out = ROOT / "private" / f"{code}.md"
    with out.open("x", encoding="utf-8") as file:
        file.write(handout(all_decks[args.deck], code))
    print(f"Deck {args.deck} saved to {out}")
    print("Fill all organizer fields before sharing only this handout.")


if __name__ == "__main__":
    main()
