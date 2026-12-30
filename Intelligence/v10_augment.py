"""Generate training-only role contrasts with exact item boundaries and known numeric roles."""
import argparse
import csv
from io import StringIO
from random import Random

from train import publish
from v7_data import NUM
from v8_data import fresh
from v10_data import V10

# Every template identifies the surface roles in source order. Vary products,
# numbers, symbols and order independently. Templates are never used at inference.
PATTERNS = {
    ("missing_price", "identifier"): (
        "ordered {model} from the manufacturer",
        "I just bought the {model} and it works well.",
        "went with the {model} in the end, paid by card",
        "I bought a {i} with order number {code}.",
        "purchased {i} at booth {code} yesterday",
    ),
    ("mixed", "identifier paid"): (
        "{model} for {p} delivered",
        "I just bought the {model} for {p}.",
        "I paid the shop on floor {n} {p} for {i}",
    ),
    ("mixed", "paid identifier"): (
        "spent {p} on my new {model}",
        "{p} for the {model} from the outlet",
    ),
    ("missing_price", "quantity"): (
        "purchased {n} lots of {i}",
        "bought {i} in the {n} {unit} size",
        "I bought a {n} pack of {i} but forgot the receipt",
        "spent my cash on {i} for all {n} of us",
        "I ended up buying the {i} in a {n} {unit} box",
    ),
    ("missing_price", "time"): (
        "Back in {year} I bought a {i}.",
        "It was {n} {period} ago that I purchased my {i}",
        "paid for {i} at {n} pm",
        "purchased {i} and it arrived {n} {period} later",
        "the {i} I ordered has been here since {year}",
    ),
    ("mixed", "quantity paid"): (
        "bought {n} packs of {i} for {p} total",
        "{n} x {i} came to {p}",
        "went for the {n} {unit} {i} and paid {p}",
    ),
    ("mixed", "time paid"): (
        "In {year} a {i} cost me {p}",
        "{n} {period} ago I paid {p} for {i}",
    ),
    ("mixed", "paid quantity"): ("just paid {p} for {n} boxes of {i}",),
    ("rate", "rate"): (
        "picked up some {i} at {p} apiece",
        "paid {p} a day for {i}",
        "the {i} I bought was {p} per {unit}",
        "I was charged {p} each for the {i}",
    ),
    ("estimate", "estimate"): (
        "I got my {i} for around {p}, can't remember exactly.",
        "It cost me roughly {p} for {i}.",
        "I paid under {p} for my {i}",
        "bought {i} for {p} give or take",
    ),
    ("share", "bill"): (
        "Between us we spent {p} on {i}",
        "our {i} bill came to {p} and we shared the cost",
        "we paid {p} for the {i}",
        "we bought {i} for {p} total",
        "including everyone, {i} was {p} altogether",
        "split the cost of {i} with a friend, total was {p}",
        "we spent a total of {p} for {i} on the way home",
        "the {i} cost us {p} all in",
    ),
    ("share", "bill paid"): (
        "we spent {b} on {i} of which I covered {p}",
        "{i} came to {b} in total and my share was {p}",
        "I chipped in on the {b} {i} bill and paid {p}",
    ),
    ("share", "paid bill"): (
        "i put {p} towards our {b} {i} tab",
        "my part of {i} was {p} out of {b}",
    ),
    ("clear", "paid"): (
        "finally bought myself a new {i} at {shop} for {p}",
        "I spent {p} at {shop} on a {i} and was happy with it.",
        "stopped in at {shop} and paid {p} for {i}",
        "Got a {i} through {shop}. It set me back {p}.",
        "My {i} cost me {p} from {shop}.",
        "My card was charged {p} by {shop} for {i}.",
        "I got the {i} online for {p} shipped",
        "{shop} charged me {p} to cover {i}",
        "The only thing I bought was {i} and I spent {p}.",
        "Since I needed a replacement, I bought a {i} for {p} including tax.",
        "I had to pay an extra {p} for {i}.",
        "I had to drop {p} on {i} when I was there",
        "The {i} I ordered was {p} after the discount",
        "I purchased my {i} from {shop} for {p} and it works fine.",
        "{i} — paid {p} yesterday",
        "just got {i} for {p} on my way back",
    ),
    ("quote", "other"): (
        "{shop} has {i} on sale for {p}",
        "a {i} usually costs {p} around here",
        "I was offered the {i} for {p}",
    ),
    ("question", "other"): ("is {p} what I paid for {i}?", "did I spend {p} at {shop} on {i}?"),
    ("plan", "other"): ("I might buy the {i} for {p} on the weekend", "I need {p} to pay for {i}"),
    ("other_payer", "other"): ("my neighbor spent {p} on {i}", "the company paid {p} for my {i}"),
    ("other", "time"): ("I spent {n} {period} looking for {i}",),
    ("other", "quantity"): ("the {i} weighs {n} {unit}",),
}


def generate():
    rng = Random(1024)
    items = sorted({r.item for r in fresh() if r.ready and r.item.replace(" ", "").isalpha()})
    out, tags = StringIO(), StringIO()
    w, t = (csv.writer(f, lineterminator="\n") for f in (out, tags))
    w.writerow(("id", "label", "event", "ready", "item", "paid", "bill", "reason", "text"))
    t.writerow(("id", "roles"))
    count = 0
    for (action, roles), patterns in PATTERNS.items():
        for template in patterns:
            for i in rng.sample(items, 22):
                count += 1
                key = f"V10S{count:04}"
                symbol = rng.choice(["", "", "", "$", "£", "€", "¥", "₹"])
                amount = str(rng.randrange(21, 690)) + rng.choice(["", "", ".50", ".99", ""])
                total = str(rng.randrange(700, 1800))
                code = str(rng.randrange(30, 999))
                model = rng.choice([i+" "+code, i+" X"+code, "Series "+code+" "+i, i+" "+code+" Pro"])
                text = template.format(i=i, p=symbol+amount, b=symbol+total, code=code, model=model,
                                       n=rng.randrange(2, 12), year=rng.randrange(1980, 2026),
                                       shop=rng.choice("Juniper Westport Skyline Fernbank Oakwell Lakeside".split()),
                                       period=rng.choice("days hours minutes months weeks years".split()),
                                       unit=rng.choice("kg inch litre ml gram oz lb cm mm".split()))
                event = action in ("missing_price", "clear", "rate", "share", "mixed", "estimate")
                item = model if "{model}" in template else i
                nums = dict(zip(roles.split(), NUM.findall(text), strict=True))
                w.writerow([key, "purchase" if event else action, int(event), int(action == "clear"),
                            item if event else "", nums.get("paid", ""), nums.get("bill", ""),
                            action if event else "none", text])
                t.writerow([key, roles])
    return out.getvalue(), tags.getvalue()


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--check", action="store_true")
    check = p.parse_args().check
    for name, content in zip(("contrasts", "contrasts_roles"), generate(), strict=True):
        publish(V10 / (name+".csv"), content, check)
