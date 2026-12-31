"""Synthetic question training contrasts. No model or evaluation input."""

from random import Random


ITEMS = ("coffee", "tea", "milk", "bread", "yogurt", "bus", "train", "fuel", "lunch",
         "dinner", "rent", "eggs", "milk powder", "apples", "parking")
DATES = {
    "today": ("today", "so far today"),
    "yesterday": ("yesterday", "the previous day"),
    "last7": ("in the past 7 days", "for the last seven days"),
    "thisWeek": ("this week", "so far this week"),
    "lastWeek": ("last week", "during the previous week"),
    "thisMonth": ("this month", "so far this month"),
    "lastMonth": ("last month", "for the previous month"),
    "thisYear": ("this year", "since the start of this year")
}
NO = ("clarify", "-", "-", "-", "-")


def q(op, names, period, names2="-", period2="-"):
    return op, names, period, names2, period2


def generate():
    rng = Random(633)
    pick = rng.choice
    for index in range(100):
        a, b, c = rng.sample(ITEMS, 3)
        p, t = rng.sample(list(DATES), 2)
        when, other = pick(DATES[p]), pick(DATES[t])
        pair = a + "," + b
        # Same date, new items. Name the original, add, remove and return to all.
        intro = pick([f"What did {a} set me back {when}?", f"My spend on {a} {when} please.",
                      f"Any idea how much went to {a} {when}?", f"Can you total {a} {when}?"])
        yield [(intro, q("total", a, p)),
               (pick([f"Now do {b}.", f"How about just {b}?", f"Now {b} for the same dates?"]), q("total", b, p)),
               (pick(["Add the two amounts.", "Both of those combined?", "How much for the pair together?"]),
                q("total", pair, p)),
               (pick([f"Plus {c} please.", f"Throw {c} into that too.", f"Count {c} in."]), q("total", pair+","+c, p)),
               (pick([f"Take {a} out of that.", f"Skip the {a} part.", f"Now minus {a}."]), q("total", b+","+c, p)),
               (pick([f"Switch to everything {other}.", f"Total across all items {other}?"]), q("total", "*", t))]

        # Reference either operand, or change one side using its position.
        left = bool(index % 2)
        i = "first" if left else "second"
        side = "left" if left else "right"
        new = q("compare", c, p, b, p) if left else q("compare", a, p, c, p)
        yield [(pick([f"{a} versus {b} {when}, which cost more?", f"Compare {a} with {b} {when}.",
                      f"How do totals for {a} and {b} compare {when}?"]), q("compare", a, p, b, p)),
               (pick([f"Make the {i} one {c}.", f"Put {c} on the {side} instead.",
                      f"Keep the rest, change the {i} item to {c}."]), new),
               (pick([f"Show the charges on the {side}.", f"List the purchases for the {i} one."]),
                q("list", c, p)),
               (pick(["How much per payment on average?", "And the mean?", "What was the average of those?"]),
                q("average", c, p))]

        yield [(f"Compare my spending on {a} {when} and {other}.", q("compare", a, p, a, t)),
               (pick([f"Run it for {b} and {c} together.", f"Same two periods for {b} and {c}."]),
                q("compare", b+","+c, p, b+","+c, t)),
               (pick([f"And the sum for the {i} period?", f"Just total the {side} side."]),
                q("total", b+","+c, p if left else t))]

        # Fictional proper nouns. The ledger cannot select by shop, location
        # or owner. Never treat a price predicate as an expense.
        vendor = pick(["Brook Arcade", "Acorn Avenue", "the riverside kiosk", "Marigold", "Trail Plaza"])
        person = pick(["Luca", "Terry", "Mel", "Leslie", "Jesse"])
        yield [(pick([f"Total for {a} from {vendor} {when}?", f"How much went on {a} at {vendor} {when}?",
                      f"Do you know what I spent at {vendor} {when}?", f"List charges at {vendor} {when}."]), NO)]
        yield [(pick([f"Tell me how much {person} spent on {a} {when}.", f"How much has {person} paid for {b} {when}?",
                      f"Show me {person}'s {a} payments {when}.", f"Anything paid by {person} {when}?"]), NO)]
        yield [(intro, q("total", a, p)),
               (pick([f"Which ones were over {index + 5}?", "Average per calendar day?",
                      "Split that by shop for me.", "Give me a breakdown by payment method.",
                      "How much was that as a percentage of my income?", "And how much of that was reimbursed?"]), NO)]


if __name__ == "__main__":
    for number, dialogue in enumerate(generate()):
        for line, label in dialogue:
            print(f"x3{number:04d}", line, *label, sep="\t")
