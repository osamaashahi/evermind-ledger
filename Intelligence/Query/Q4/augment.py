"""Training-only English repair sequences. Print seven TSV fields per turn."""

from random import Random


ITEMS = ("coffee", "tea", "milk", "bread", "yogurt", "bus", "train", "fuel", "lunch",
         "dinner", "rent", "eggs", "milk powder", "apples", "parking")
DATES = {
    "today": ("today", "today so far"),
    "yesterday": ("yesterday", "the previous day"),
    "last7": ("the past seven days", "the last 7 days including today"),
    "thisWeek": ("this week", "this week so far"),
    "lastWeek": ("last week", "the previous week"),
    "thisMonth": ("this month", "this month to date"),
    "lastMonth": ("last month", "the previous month"),
    "thisYear": ("this year", "this year so far"),
}
VAGUE = ("recently", "lately", "the other day", "a while ago", "in the past few days",
         "in the last few weeks", "the other week", "over the last little while")
METRICS = {
    "list": ("Show my payments for", "Can you pull up each purchase for", "I need all the receipts for"),
    "total": ("Can you add up what I paid for", "How much did I spend on", "My spending total for"),
    "count": ("Count my payments for", "How many times did I pay for", "How many charges were there for"),
    "exists": ("Did I spend anything on", "Were there any payments for", "Did I make a payment for"),
    "average": ("How much per payment on average for", "What's my mean transaction amount for"),
    "smallest": ("Find my smallest payment for", "Which was the cheapest single purchase for"),
    "largest": ("Which was the largest single expense for", "Find my highest payment for"),
    "first": ("What was my first transaction for", "Find the earliest payment for"),
    "latest": ("Show me the most recent payment for", "When was the last time I paid for"),
}
NO = ("clarify", "-", "-", "-", "-")


def q(op, names, period, other="-", second="-"):
    return op, names, period, other, second


def generate():
    """One group per yield. Each round covers the same ten scenario families."""
    rng = Random(49517)
    pick = rng.choice
    for i in range(34):
        a, b, c, d = rng.sample(ITEMS, 4)
        p, t, u = rng.sample(list(DATES), 3)
        when, other, new = (pick(DATES[k]) for k in (p, t, u))
        period = "over " + when if p == "last7" else when
        target = "over " + other if t == "last7" else other
        interval = "over " + new if u == "last7" else new
        pair = a + "," + b
        op = tuple(METRICS)[i % len(METRICS)]
        ask = pick(METRICS[op])

        # The missing date can be supplied without repeating the item.
        yield [(f"{ask} {a} {pick(VAGUE)}?", NO),
               (pick([f"I meant {when}.", f"Let's use {when}.", f"{when} only",
                      f"Sorry, the period is {when}.", f"Make it {when}, please."]), q(op, a, p)),
               (pick([f"And for {b} instead?", f"Do the same with {b} for that period.",
                      f"Change the item to {b} please."]), q(op, b, p))]

        # Preserve the order of two items even while asking for a window.
        yield [(pick([f"Compare {a} and {b} {pick(VAGUE)}.",
                      f"How did my spending on {a} compare to {b} {pick(VAGUE)}?",
                      f"Which did I spend more on {pick(VAGUE)}, {a} or {b}?"]), NO),
               (pick([f"For both, use {when}.", f"I mean {when} on both sides.",
                      f"Compare them over {when}."]), q("compare", a, p, b, p)),
               (pick([f"Switch the {b} part to {other}.", f"Use {other} for {b} only.",
                      f"Move just the second side to {other}."]), q("compare", a, p, b, t))]

        # A non-temporal constraint needs explicit withdrawal. Date edits
        # alone cannot rescue the same request in the contrasting group.
        shop = pick(["Oak Market", "the local shop", "Pine Street", "Maple Corner", "the station"])
        person = pick(["Fran", "Dana", "Kai", "Morgan", "Dev", "Bailey"])
        amount = rng.randint(7, 99)
        query, metric, retract = [
            (f"How much did {person} spend on {b} {period}?", "total",
             pick([f"I meant my own spending, leave {person} out.",
                   f"Not {person}, I meant how much I paid for {b}."])),
            (f"List my payments for {b} at {shop} {period}.", "list",
             pick([f"Include every store for {b} after all.",
                   f"Ignore the location, show all my {b} payments for that period."])),
            (f"How many payments for {b} above {amount} {period}?", "count",
             pick([f"Count {b} payments of any amount then.",
                   f"Drop the minimum of {amount}, give me the full count."])),
            (f"What did I pay in cash for {b} {period}?", "total",
             pick([f"Forget the cash restriction, all payment methods for {b}.",
                   f"Never mind how I paid. Total all {b} payments then."])),
            (f"Can I see all card charges for {b} {period}?", "list",
             pick([f"All payment methods are fine, include all my {b} payments.",
                   f"Ignore the card part. Show every {b} charge."])),
        ][i % 5]
        yield [(query, NO), (retract, q(metric, b, p)),
               (f"Same for {c}, over that same period.", q(metric, c, p))]
        yield [(query, NO),
               (pick([f"Change the dates to {new}.", f"Try {other} instead.",
                      f"Correction, the item was {c}.", f"Try the same filter for {d}."]), NO),
               (pick([f"Only if the amount is above {amount + 3}.", f"How about {a} in that case?",
                      f"And {new} too?", f"I meant the ones at {shop}."]), NO),
               (f"New topic. Total my spending on {d} for {other}.", q("total", d, t))]

        # A scope with no item antecedent can be repaired by naming the item.
        yield [(f"{ask} {pick(['it', 'that item', 'that'])} {period}?", NO),
               (pick([f"That was {c}.", f"By that I mean {c}.", f"I was referring to {c}.",
                      f"The item is {c}, sorry."]), q(op, c, p)),
               (pick([f"Now for {new}.", f"Same question for {new} instead of {when}.",
                      f"Make the dates {new} please."]), q(op, c, u))]

        # A fresh, fully specified query discards the unsatisfied request.
        yield [(f"Show every purchase for {a} {period}.", q("list", a, p)),
               (pick([f"Did {person} pay for {b} too?", f"What fraction of my budget went toward {b}?",
                      f"When do I need to pay for {b} next?", f"How much do I owe for {b} at {shop}?"]), NO),
               (pick([f"Forget all that. How much have I spent in total for {new}?",
                      f"Instead, sum up everything I paid {interval}.",
                      f"Start over, my overall spending for {new} please."]), q("total", "*", u)),
               (pick([f"For {d} alone?", f"Limit that total to {d}.",
                      f"Just the amount for {d} this time."]), q("total", d, u))]

        # Edit a list in place, then distinguish combining from comparing.
        yield [(f"List my {a} and {b} payments for {when}.", q("list", pair, p)),
               (pick([f"Replace {b} with {c}, leave {a} in.",
                      f"Use {c} where I said {b}.", f"Get rid of {b} and add {c}."]), q("list", a + "," + c, p)),
               (f"Now compare spending on {a} against {c} for that time.", q("compare", a, p, c, p)),
               (pick([f"Total both {a} and {c} together.",
                      f"Give me one combined amount for {a} and {c} for {when}."]), q("total", a + "," + c, p))]

        # Ask for both a single expense and the complete set of payments.
        adjective, extremum = pick([("highest", "largest"), ("smallest", "smallest"),
                                    ("largest", "largest"), ("lowest", "smallest")])
        yield [(f"Show my {adjective} single {b} payment {target}.", q(extremum, b, t)),
               (pick([f"Actually list all my {b} payments for that same time.",
                      f"Show every {b} payment for {other}, please."]), q("list", b, t)),
               (pick([f"What did those {b} payments add up to?", f"Sum them up for {other}.",
                      f"How much for {b} altogether then?"]), q("total", b, t)),
               (pick([f"Break my payments for {b} down by day.", f"How much per day for {b}?",
                      f"Group my {b} payments for {other} by merchant."]), NO)]

        # Fill one missing comparison operand. Specifying that operand is
        # essential, a different date in a filter query is not sufficient.
        left = f"Compare my spending on {d} {interval}."
        if i % 2:
            comparison = (f"Against my spending on {a} in the same period.", q("compare", d, u, a, u))
            follow = (f"Now use {when} on both sides.", q("compare", d, p, a, p))
        else:
            comparison = (f"Use {other} as the reference period.", q("compare", d, u, d, t))
            follow = (f"Show that comparison for {b} instead.", q("compare", b, u, b, t))
        yield [(left, NO), comparison, follow]

        # An explicit cancellation ends the chain. Do not inherit a stale
        # day or item from an unrelated successful selection.
        yield [(f"How much in total for {a} {target}?", q("total", a, t)),
               (f"How much did I pay for {d} {pick(VAGUE)}?", NO),
               (pick([f"Forget the {d} question.", f"Leave {d} alone, never mind.",
                      f"Cancel that question about {d}."]), NO),
               (pick([f"How about {when} then?", f"Make that {new}.", f"Same for {new}?"]), NO)]


if __name__ == "__main__":
    for number, dialogue in enumerate(generate()):
        for text, label in dialogue:
            print(f"q4g{number:04d}", text, *label, sep="\t")
