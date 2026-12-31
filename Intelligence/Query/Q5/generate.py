"""Generate synthetic training conversations without consulting models or benchmarks."""

from random import Random

FAMILIES = ("period", "withdraw", "operation", "compare", "items", "unsupported", "followup", "reset")
ITEMS = ("coffee", "tea", "milk", "bread", "yogurt", "bus", "train", "fuel", "lunch",
         "dinner", "rent", "eggs", "milk powder", "apples", "parking")
DATES = {
    "today": ("today", "today so far"),
    "yesterday": ("yesterday", "the previous day"),
    "last7": ("the last seven days", "the past 7 days including today"),
    "thisWeek": ("this week", "this week so far"),
    "lastWeek": ("last week", "the previous week"),
    "thisMonth": ("this month", "this month to date"),
    "lastMonth": ("last month", "the previous month"),
    "thisYear": ("this year", "this year so far"),
}
VAGUE = ("recently", "a little while back", "in the last few weeks", "lately",
         "in the past few days", "the other day", "a few weeks ago", "a while ago")
# Each metric has full questions and elliptical references to an existing set.
METRICS = {
    "total": (("What did I spend in total on", "How much went towards", "Add up my payments for"),
              ("And their total?", "How much did those come to?", "Add them up for me.")),
    "list": (("Show all my payments for", "Pull up the transactions for", "List my purchases for"),
             ("Can I see them all?", "List each of those payments.", "Show me the individual charges.")),
    "count": (("How many payments did I make for", "Count my transactions for", "How many times did I pay for"),
              ("How many were there?", "Count those for me.", "And the number of payments?")),
    "exists": (("Were there any payments for", "Did I pay anything for", "Did I spend any money on"),
               ("Were there any at all?", "Did I make any such payments?", "Any transactions like that?")),
    "average": (("What's my average payment for", "Mean amount per purchase for", "Average charge for"),
                ("What's the average of those?", "Mean per payment?", "And the average amount?")),
    "largest": (("Find my biggest payment for", "What's the most I paid at once for", "Highest single charge for"),
                ("Which was the largest?", "Highest single one?", "The biggest payment out of those?")),
    "smallest": (("Find my lowest payment for", "What's the least I paid at once for", "Smallest charge for"),
                 ("Which was the smallest?", "Lowest of the bunch?", "Show me the smallest one.")),
    "first": (("When did I first pay for", "Find my earliest payment for", "Show the first charge for"),
              ("When was the first one?", "Show the earliest of those.", "And the first payment?")),
    "latest": (("When did I last pay for", "Find my most recent payment for", "Show the latest charge for"),
               ("When was the last one?", "Show the most recent of those.", "And the latest payment?")),
}
NO = ("clarify", "-", "-", "-", "-")


def frame(op, item, date, other="-", second="-"):
    return op, item, date, other, second


def _dialogue(family, rng, index):
    pick = rng.choice
    a, b, c = rng.sample(ITEMS, 3)
    while {"milk", "milk powder"}.issubset((a, b, c)):
        a, b, c = rng.sample(ITEMS, 3)
    p, t, u = rng.sample(tuple(DATES), 3)
    when, then, later = (pick(DATES[k]) for k in (p, t, u))
    op, alt = rng.sample(tuple(METRICS), 2)
    ask = pick(METRICS[op][0])
    here = f"over {when}" if p == "last7" else when
    there = f"over {then}" if t == "last7" else then
    start = (f"{ask} {a} {here}?", frame(op, a, p))
    change_date = pick((f"And for {then}?", f"Make it {then}.", f"Same question for {then}.",
                        f"Switch the dates to {then}.", f"Try {then} instead."))
    change_item = pick((f"What about {b} instead?", f"Do the same for {b}.",
                        f"Just {b} this time.", f"Change the item to {b}."))
    shop = pick(("the corner shop", "the station", "Elm Market", "the mall", "the airport"))
    person = pick(("Alex", "Jo", "Sam", "Drew", "Kim", "Jordan"))
    limit = rng.randint(5, 240)

    if family == "period":
        vague = pick(VAGUE)
        repair = pick((f"For {when}.", f"By that I mean {when}.", f"Let's say {when}.",
                       f"Use {when} please.", when, f"Sorry, {when}.", f"The date range is {when}."))
        if index % 4 == 0:
            return [(f"Compare spending on {a} versus {b} {vague}.", NO),
                    (repair, frame("compare", a, p, b, p)),
                    (f"Use {then} for both now.", frame("compare", a, t, b, t))]
        return [(f"{ask} {a} {vague}?", NO), (repair, frame(op, a, p)),
                (change_item, frame(op, b, p)), (change_date, frame(op, b, t))]

    if family == "withdraw":
        # A date or item change does not cancel an unsupported restriction.
        restriction, remove = pick((
            (f"at {shop}", ("Any store is fine.", "Drop the location filter.", "Ignore where I paid.")),
            (f"above {limit}", ("Any amount is fine.", "Forget the minimum.", "No amount limit then.")),
            ("in cash", ("Forget the cash part.", "Any payment method.", "Ignore how I paid.")),
            ("by card", ("Drop the card filter.", "All payment methods then.", "Any form of payment is fine.")),
        ))
        if rng.randrange(5) == 0:
            first = (f"How much did {person} spend on {a} {here}?", NO)
            op = "total"
            remove_filter = pick((f"I meant my spending. Ignore {person}.", "Just what I paid myself then."))
        else:
            first = (pick((f"{ask} {a} {here}? Only payments {restriction}.",
                           f"{ask} {a} {here}? Limit it to charges {restriction}.")), NO)
            remove_filter = pick(remove)
        edits = [
            [(remove_filter, frame(op, a, p)), (change_date, frame(op, a, t))],
            [(change_date, NO), (remove_filter, frame(op, a, t))],
            [(change_item, NO), (remove_filter, frame(op, b, p))],
            [(change_item, NO), (change_date, NO), (remove_filter, frame(op, b, t))],
        ]
        return [first, *edits[index % len(edits)]]

    if family == "operation":
        bad, good, replacement = pick((
            ("median payment", "average", ("Just the mean per payment.", "Average instead, please.")),
            ("daily average", "average", ("Per payment, not per day.", "Use the average transaction amount.")),
            ("breakdown by shop", "list", ("List each payment instead.", "Show all the transactions ungrouped.")),
            ("total for each day", "total", ("Just one total for that whole period.", "Sum it all together instead.")),
            ("most frequent amount", "largest", ("Give me the largest single amount instead.", "Highest payment then.")),
            ("number of distinct stores", "count", ("Count payments instead.", "Just how many transactions were there?")),
        ))
        question = pick((f"Can I get the {bad} for {a} {here}?", f"Show the {bad} for {a} for {when}.",
                         f"What's the {bad} for {a} {here}?"))
        return [(question, NO),
                (pick(replacement), frame(good, a, p)),
                (change_date, frame(good, a, t)), (change_item, frame(good, b, t))]

    if family == "compare":
        if index % 3 == 0:
            return [(f"Compare my spending on {a} {here} with {there}.", frame("compare", a, p, a, t)),
                    (pick((f"Change the first period to {later}.", f"Use {later} on the left.")),
                     frame("compare", a, u, a, t)),
                    (change_item, frame("compare", b, u, b, t))]
        opening = pick((f"Compare {a} with {b} for {when}.", f"{a} vs {b} spending {here}?",
                        f"Which cost me more {here}, {a} or {b}?"))
        if index % 3 == 1:
            edit = pick((f"For {b} use {then}.", f"Move only the second side to {then}."))
            return [(opening, frame("compare", a, p, b, p)),
                    (edit, frame("compare", a, p, b, t)),
                    (pick(("Swap the two sides.", "Reverse that comparison.", "Switch left and right.")), frame("compare", b, t, a, p))]
        return [(opening, frame("compare", a, p, b, p)),
                (pick((f"Replace {a} with {c}.", f"Use {c} on the left instead.")), frame("compare", c, p, b, p)),
                (f"Now use {then} for both.", frame("compare", c, t, b, t)),
                (f"Add {c} and {b} together for {then}.", frame("total", f"{c},{b}", t))]

    if family == "items":
        include = pick((f"Include {b} too.", f"Add {b} to that selection.", f"Use both {a} and {b} for that search."))
        replace = pick((f"Replace {b} with {c}.", f"Use {c} instead of {b}.", f"Keep {a} but switch {b} to {c}."))
        remove = pick((f"Remove {a} from that.", f"Leave out {a}.", f"Just {c} on its own."))
        pair = (include, frame(op, f"{a},{b}", p))
        if index % 2:
            return [start, pair, (replace, frame(op, f"{a},{c}", p)), (remove, frame(op, c, p))]
        return [start, pair, (change_date, frame(op, f"{a},{b}", t)),
                (replace, frame(op, f"{a},{c}", t)), (remove, frame(op, c, t))]

    if family == "unsupported":
        # Contrast a supported request with a narrowly different unsupported one.
        bad, good, metric = pick((
            (f"How much did {person} spend on {a}", f"How much did I spend on {a}", "total"),
            (f"List my {a} payments at {shop}", f"List my {a} payments", "list"),
            (f"Count my {a} payments below {limit}", f"Count my {a} payments", "count"),
            (f"Did I pay for {a} in cash", f"Did I pay for {a}", "exists"),
            (f"How much was I quoted for {a}", f"How much did I pay for {a}", "total"),
            (f"Show the median payment for {a}", f"Show the average payment for {a}", "average"),
            (f"List my planned purchases for {a}", f"List my purchases for {a}", "list"),
        ))
        negative = (f"{bad} {here}?", NO)
        positive = (f"{good} {here}?", frame(metric, a, p))
        if index % 2:
            return [positive, negative, (change_date, NO)]
        return [negative, (f"Start over. {positive[0]}", positive[1]), (change_date, frame(metric, a, t))]

    if family == "followup":
        # Start with a collection so "those" refers to payments, not a scalar.
        op, alt = rng.sample([key for key in METRICS if key != "list"], 2)
        first = (f"{pick(METRICS['list'][0])} {a} {here}.", frame("list", a, p))
        turns = [first, (pick(METRICS[op][1]), frame(op, a, p))]
        if index % 2:
            return [*turns, (change_item, frame(op, b, p)), (change_date, frame(op, b, t))]
        return [*turns, (f"{pick(METRICS[alt][0])} that item {here}?", frame(alt, a, p)),
                (change_date, frame(alt, a, t))]

    # Reset after ambiguity. Distinguish a genuinely new question from a
    # dangling follow-up after explicit cancellation.
    ambiguous = pick((f"Can you compare my {b} spending to my budget {there}?", f"How much for {b} {pick(VAGUE)}?",
                      f"Did {person} pay for {b} {there}?", f"List my {b} payments at {shop} {there}."))
    turns = [start, (ambiguous, NO)]
    if index % 3 == 0:
        return [*turns, (pick(("Cancel that.", "Never mind.", "Forget both questions.")), NO),
                (f"And for {later}?", NO)]
    fresh = pick(("New question. ", "Start over. ", "Forget that. ", "Moving on. ", ""))
    if index % 3 == 1:
        return [*turns, (f"{fresh}Total all my spending for {later}.", frame("total", "*", u)),
                (f"Just {c} please.", frame("total", c, u))]
    return [*turns, (f"{fresh}{pick(METRICS[alt][0])} {c} for {later}?", frame(alt, c, u)),
            (change_date, frame(alt, c, t))]


def generate(family: str, count: int, seed: int):
    """Yield a reproducible prefix of distinct dialogues for one failure family."""
    if family not in FAMILIES or count < 0:
        raise ValueError((family, count))
    rng = Random(seed)
    seen = set()
    for index in range(count):
        for _ in range(100):
            turns = _dialogue(family, rng, index)
            key = tuple(text.casefold() for text, _ in turns)
            if key not in seen:
                seen.add(key)
                yield turns
                break
        else:
            raise ValueError(f"Ran out of distinct {family} dialogues at {index}")
