"""Training-only synthetic contrasts. Vary number roles independently of item identity."""
import argparse
import csv
from io import StringIO
from random import Random

from train import publish
import v8_data
from v9_data import V9

# Each template is a training example generator, never consulted during inference.
MISSING = (
    "I bought the {i} {n} {period} ago.",
    "got my {i} just over {n} {period} back",
    "I bought a {i} that lasted {n} {period}.",
    "I already paid for {i}, arriving in {n} {period}.",
    "I ordered the {i} and waited {n} {period} for delivery",
    "My {i} that I bought has a {n} year warranty.",
    "I bought a {n} {unit} {i}",
    "purchased the {i} in size {n}",
    "I bought my {i} in {year} and it's still fine",
    "I went for the {i}, bought it on the {n}th.",
    "I spent {n} {period} looking at the {i} before I finally bought it.",
    "got a new {i} for my {n} year old",
    "grabbed {i} for {n} people",
    "My {i} arrived today, I ordered it {n} {period} earlier.",
    "Bought a {i} which weighs {n} {unit}.",
    "paid for the {i} and have used it {n} times already",
)
PAID = (
    "I only spent {p} on the {i} and I am happy with it.",
    "I bought a nice {p} {i} and would recommend it.",
    "Picked up the {i} for {p} and haven't used it yet.",
    "I paid a fee of {p} for {i}.",
    "I bought my {i} used. It cost me {p}.",
    "{i} that I purchased for {p} online",
    "For my {i} I ended up having to pay {p}.",
    "the {i} cost me another {p} on top of that",
    "I actually went ahead and ordered the {i}, {p} total.",
    "For what it's worth, I got my {i} for {p} brand new",
    "I have just paid {p} for a new {i}, which should arrive tomorrow.",
    "The shop charged me {p} for the {i} last Friday.",
    "Signed up for the {i} for {p}",
    "I purchased the {i} with my own money ({p}).",
    "used {i} bought for {p}, I wouldn't pay any more than that",
    "I booked the {i} on their website and had to pay {p} in cash",
)
MIXED = (
    "I got the {i} for {p} about {n} {period} ago",
    "Paid {p} for {i} in {year}.",
    "I paid {p} for the {n} {unit} {i}",
    "My {i} arrived after {n} {period} and cost {p}.",
)
CONTROLS = (
    ("quote", "A decent {i} will cost you {p}."),
    ("quote", "They want {p} for the {i} around here"),
    ("other", "I spent {n} {period} trying to fix my {i}."),
    ("other", "My {i} weighs about {n} {unit}."),
    ("plan", "I would have bought a {i} for {p} if I could"),
    ("other_payer", "A friend of mine bought the {i} for {p} online."),
    ("question", "Do you think I paid too much for the {i} at {p}?"),
    ("denial", "I nearly spent {p} on that {i}, glad I didn't."),
)


def generate():
    rng = Random(9081)
    items = sorted({r.item for r in v8_data.fresh() if r.ready and r.item.replace(" ", "").isalpha()})
    rng.shuffle(items)
    buf = StringIO()
    w = csv.writer(buf, lineterminator="\n")
    w.writerow(("id", "label", "event", "ready", "item", "paid", "bill", "reason", "text"))
    templates = [("purchase", reason, t) for reason, group in
                 (("missing_price", MISSING), ("clear", PAID), ("mixed", MIXED)) for t in group]
    templates.extend((label, "none", t) for label, t in CONTROLS)
    j = 0
    for label, reason, template in templates:
        for i in rng.sample(items, 20):
            j += 1
            amount = str(rng.randrange(18, 899)) + rng.choice(("", ".90", ".50", "", ""))
            p = rng.choice(("", "", "£", "€", "$", "¥", "₹")) + amount
            text = template.format(i=i, p=p, n=rng.randrange(2, 16), year=rng.randrange(1990, 2025),
                                   period=rng.choice("weeks years hours days minutes months".split()),
                                   unit=rng.choice("oz kg lbs cm litre inch mm gallon inch".split()))
            event = label == "purchase"
            w.writerow([f"V9S{j:04}", label, int(event), int(reason == "clear"), i if event else "",
                        amount if event and reason != "missing_price" else "", "", reason, text])
    return buf.getvalue()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    publish(V9 / "contrasts.csv", generate(), parser.parse_args().check)
