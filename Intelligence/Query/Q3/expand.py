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

    # Mix shorter requests, date paraphrases and whole selection changes.
    for index in range(80):
        a, b, c, d = rng.sample(ITEMS, 4)
        p, t = rng.sample(list(DATES), 2)
        when, other = pick(DATES[p]), pick(DATES[t])
        comparison = q("compare", a, p, b, p)
        group = a + "," + b
        yield [(f"Sum up my {a} expenses {when}.", q("total", a, p)),
               (f"And my {b} payments?", q("total", b, p)),
               (pick(["Put those two side by side.", "Show how the two compare.",
                      "Could you compare both of those?", "I'd like a comparison of them."]), comparison),
               (f"Move {b} to {other}.", q("compare", a, p, b, t)),
               (f"Change the period for {a} to {other} too.", q("compare", a, t, b, t)),
               (pick([f"{b} only.", f"Just the amount for {b}."]), q("total", b, t))]
        yield [(pick([f"Total spent on {a}, {b} and {c} {when}?",
                      f"Can you add up my payments for {a}, {b} and {c} {when}?"]), q("total", group+","+c, p)),
               (pick([f"Subtract {c} please.", f"Leave just {a} and {b}.", f"Remove {c} from that."]), q("total", group, p)),
               (pick([f"Compare those with {c}.", f"How did {a} and {b} together compare to {c}?",
                      f"Compare both {a} and {b} combined against {c}."]), q("compare", group, p, c, p)),
               (f"Replace {c} with {d}.", q("compare", group, p, d, p))]
        op, adjective = pick([("largest", "largest"), ("largest", "highest"), ("largest", "biggest"),
                              ("smallest", "smallest"), ("smallest", "lowest"), ("first", "earliest"),
                              ("latest", "latest"), ("latest", "most recent")])
        yield [(pick([f"Show me the {adjective} {a} payment {when}.",
                      f"Find my {adjective} single expense {when} for {a}."]), q(op, a, p)),
               (pick(["I want the figure across all dates.", "Same thing over my whole history."]), q(op, a, "*"))]
        yield [(pick([f"Any purchases for {a} or {b} {when}?", f"Was there a payment for {a} or {b} {when}?"]),
                q("exists", group, p)), ("What was the sum of those?", q("total", group, p)),
               (f"Isolate the {a} amount.", q("total", a, p))]
        yield [(pick([f"Have my {a} expenses increased {when}?", f"Was my {a} spending excessive {when}?",
                      f"Am I paying too much for {a}?", f"Did I spend more on {a} {when}?",
                      f"Has the cost of {a} gone up?", f"Is {a} higher than usual {when}?"]), NO)]
        yield [(pick([f"How much went toward {b} recently?", f"Total spent on {a} these days?",
                      f"Show me my last few {b} payments.", "How much have I spent lately?",
                      f"What did I spend on {a} a while ago?"]), NO)]
        yield [(pick([f"My {c} spending looks high {when}.", f"I paid for {a} {when}.",
                      f"I've been spending a lot on {b}.", f"I need to control spending on {a}."]), NO)]
        yield [(pick([f"How much did I spend {when}?", f"How much did I pay in total {when}?",
                      f"How much have I spent in all {when}?", f"What were my total expenses {when}?",
                      f"What's my spending been like {when}?", f"Amount spent {when}?"]), q("total", "*", p)),
               (pick(["Show every transaction.", "My purchase history for that period?"]), q("list", "*", p)),
               (pick(["And how much was that all together?", "What do those come to?", "Total of that group?"]),
                q("total", "*", p))]


    for index in range(50):
        a, b = rng.sample(ITEMS, 2)
        p, t = rng.sample(list(DATES), 2)
        when, other = pick(DATES[p]), pick(DATES[t])
        yield [(f"What did I spend on {a} and {b} {when}?", q("total", a+","+b, p)),
               (pick(["Compare the two for me.", "Now can you compare them?", "How do those two stack up?"]),
                q("compare", a, p, b, p)),
               (f"Put {a} in {other} instead.", q("compare", a, t, b, p))]
        yield [(f"Total payments on {a} {when}?", q("total", a, p)),
               (f"Compare {a} to all my expenses in that period.", q("compare", a, p, "*", p))]
        yield [(f"Total my spending {when} for {a}.", q("total", a, p)),
               (f"Compare everything I spent with the part on {a}.", q("compare", "*", p, a, p))]


if __name__ == "__main__":
    for number, dialogue in enumerate(generate()):
        for line, label in dialogue:
            print(f"x3{number:04d}", line, *label, sep="\t")
