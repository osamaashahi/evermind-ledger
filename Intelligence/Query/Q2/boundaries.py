"""Emit synthetic contrastive conversations for training the question verifier.

Each bxNNN_a / bxNNN_b pair shares a semantic contrast. Keep the prefix
before "_" together in any split. A branch is one complete conversation.
The suffix is shuffled and has no label meaning. Amounts are examples of
unsupported filters, never supplied as answers or interpreted as prices.
"""

from random import Random
import re


DATES = {
    "today": "today", "yesterday": "yesterday", "thisWeek": "this week",
    "lastWeek": "last week", "thisMonth": "this month", "lastMonth": "last month",
    "thisYear": "this year", "last7": "over the past 7 days", "*": "across all dates",
}
# Only include examples where the unit and the product make sense together.
GOODS = {
    "coffee": ("cups", "cup"), "tea": ("pots", "pot"), "milk": ("bottles", "bottle"),
    "yogurt": ("tubs", "tub"), "fuel": ("litres", "litre"), "bread": ("loaves", "loaf"),
    "eggs": ("cartons", "carton"), "milk powder": ("bags", "bag"), "apples": ("kilos", "kilo"),
}
ITEMS = (*GOODS, "bus", "train", "parking", "lunch", "dinner", "rent")
CLARIFY = ("clarify", "-", "-", "-", "-")

# Replace a small span of each question to add a constraint the ledger
# cannot honor. The same clause can occur alone or within a conversation.
# {i} is a bare item, {x} the item with an article where needed, {d} a
# date or reference to a previously stated period, {y} a second item.
CONTRASTS = {
    "merchant": [
        ("total", "How much went on {x} {d}?", "How much went on {x} at {shop} {d}?"),
        ("list", "Pull up my {i} purchases {d}.", "Pull up my {i} purchases from {shop} {d}."),
        ("average", "Average {i} payment {d}?", "Average {i} payment at {shop} {d}?"),
        ("latest", "My last {i} purchase {d}?", "My last {i} purchase near work {d}?"),
        ("exists", "Did I buy {x} {d}?", "Did I buy {x} from the corner place {d}?"),
        ("smallest", "Cheapest {i} purchase {d} please.", "Cheapest {i} purchase downtown {d} please."),
        ("count", "How often did I buy {x} {d}?", "How often did I buy {x} at the market {d}?"),
        ("first", "When did I first pay for {x} {d}?", "Where did I first pay for {x} {d}?"),
    ],
    "payer": [
        ("total", "How much did I pay for {x} {d}?", "How much did {name} pay for {x} {d}?"),
        ("count", "How many {i} payments did I make {d}?", "How many {i} payments did my partner make {d}?"),
        ("list", "Show my {i} expenses {d}.", "Show my roommate's {i} expenses {d}."),
        ("exists", "Did I pay for {x} {d}?", "Did my sister pay for {x} {d}?"),
        ("latest", "When did I last pay for {x} {d}?", "When did {name} last cover {x} {d}?"),
        ("largest", "Biggest {i} payment of mine {d}?", "Biggest {i} payment of theirs {d}?"),
        ("average", "What did I pay on average for {x} {d}?", "What did we each pay on average for {x} {d}?"),
        ("compare", "Compare my {i} and {j} spending {d}.", "Compare my {i} and {name}'s {j} spending {d}."),
    ],
    "quantity": [
        ("count", "How many purchases of {x} did I make {d}?", "How many {units} of {x} did I buy {d}?"),
        ("average", "Average cost per {i} purchase {d}?", "Average cost per {unit} of {x} {d}?"),
        ("total", "Total spent on {i} {d}?", "Total spent on bulk {x} only {d}?"),
        ("first", "What was my first {i} purchase {d}?", "What was my first {i} purchase of two {units} {d}?"),
        ("list", "List each {i} purchase {d}.", "List the number of {units} in each {i} purchase {d}."),
        ("smallest", "Lowest price I paid in one go for {i} {d}?", "Lowest price I paid per {unit} of {x} {d}?"),
        ("exists", "Did I get any {x} {d}?", "Did I get more than three {units} of {x} {d}?"),
        ("count", "Count my {i} transactions {d}.", "Count the {units} of {x} I got {d}."),
    ],
    "budget": [
        ("total", "How much did I spend on {x} {d}?", "How much could I spend on {x} {d}?"),
        ("total", "What was my {i} spend {d}?", "What was my {i} allowance {d}?"),
        ("compare", "Compare {i} spending with {j} spending {d}.", "Compare {i} spending with the {j} budget {d}."),
        ("exists", "Did I spend anything on {x} {d}?", "Did I overspend on {x} {d}?"),
        ("total", "Total of my {i} expenses {d}?", "Total of my unplanned {i} expenses {d}?"),
        ("average", "How much did I pay on average for {x} {d}?", "How much should I pay on average for {x} {d}?"),
        ("list", "Show the {i} payments {d}.", "Show the {i} payments over my limit {d}."),
        ("total", "What did I pay for {x} {d}?", "What did I set aside for {x} {d}?"),
    ],
    "negation": [
        ("list", "Show payments for {x} {d}.", "Show payments for anything but {x} {d}."),
        ("count", "Count {i} transactions {d}.", "Count all transactions except {i} {d}."),
        ("exists", "Did I spend anything on {x} {d}?", "Did I spend anything besides {x} {d}?"),
        ("total", "Total for {x} and {y} {d}.", "Total excluding {x} and {y} {d}."),
        ("latest", "Last payment for {x} {d}?", "Last payment that wasn't for {x} {d}?"),
        ("largest", "Biggest expense for {x} {d}?", "Biggest expense other than {x} {d}?"),
        ("first", "My first {i} payment {d}?", "My first payment {d} apart from {x}?"),
        ("average", "Average payment for {x} {d}?", "Average payment for everything but {x} {d}?"),
    ],
    "threshold": [
        ("total", "Add up my {i} expenses {d}.", "Add up my {i} expenses above {n} {d}."),
        ("count", "Count {i} purchases {d}.", "Count {i} purchases under {n} {d}."),
        ("smallest", "Smallest {i} payment {d}?", "Smallest {i} payment over {n} {d}?"),
        ("exists", "Did I pay for {x} {d}?", "Did I pay exactly {n} for {x} {d}?"),
        ("average", "Average {i} transaction {d}?", "Average {i} transaction below ten {d}?"),
        ("latest", "Last time I paid for {x} {d}?", "Last time I paid at least {n} for {x} {d}?"),
        ("largest", "Highest {i} payment {d}?", "Highest {i} payment less than fifty {d}?"),
        ("list", "Show my {i} charges {d}.", "Show my {i} charges {d} between 5 and {n}."),
    ],
    "grouping": [
        ("total", "Give me one total for {x} and {y} {d}.", "Give me totals by vendor for {x} and {y} {d}."),
        ("count", "Number of {x} payments {d}?", "Number of distinct days I paid for {x} {d}?"),
        ("average", "What did I average per payment for {x} {d}?", "What did I average per day for {x} {d}?"),
        ("list", "List my {i} expenses {d}.", "List my {i} expenses grouped by weekday {d}."),
        ("compare", "Compare totals for {x} and {y} {d}.", "Compare averages for {x} and {y} {d}."),
        ("largest", "Which {i} payment was highest {d}?", "Which day had the highest {i} total {d}?"),
        ("first", "Show the first {i} charge {d}.", "Show the first {i} charge each week {d}."),
        ("list", "Every {i} payment {d}, please.", "Every {i} payment {d} sorted by amount, please."),
    ],
    "recurrence": [
        ("exists", "Any {i} payments {d}?", "Any recurring {i} payments {d}?"),
        ("total", "My {i} total {d}?", "My {i} total on weekdays only {d}?"),
        ("count", "How often did I pay for {x} {d}?", "How often did I pay for {x} on weekends {d}?"),
        ("list", "Show me the {i} entries {d}.", "Show me the duplicate {i} entries {d}."),
        ("exists", "Did I pay for {x} {d}?", "Did I pay for {x} every day {d}?"),
        ("first", "Find my first {i} transaction {d}.", "Find my first scheduled {i} transaction {d}."),
        ("latest", "Most recent {i} payment {d}?", "Most recent automatic {i} payment {d}?"),
        ("average", "The average {i} payment {d}?", "The average time between {i} payments {d}?"),
    ],
    "channel": [
        ("count", "Count payments for {x} {d}.", "Count contactless payments for {x} {d}."),
        ("total", "How much went toward {x} {d}?", "How much went toward {x} by bank transfer {d}?"),
        ("first", "My first payment for {x} {d}?", "My first online payment for {x} {d}?"),
        ("largest", "Find my largest {i} transaction {d}.", "Find my largest {i} transaction on debit {d}."),
        ("list", "Can I see my {i} purchases {d}?", "Can I see my in-person {i} purchases {d}?"),
        ("exists", "Did I spend money on {x} {d}?", "Did I spend cash on {x} {d}?"),
        ("average", "What was the average {i} payment {d}?", "What was the average {i} payment from my wallet {d}?"),
        ("smallest", "Cheapest payment for {x} {d}?", "Cheapest payment for {x} via the app {d}?"),
    ],
    "time": [
        ("count", "How many payments for {x} {d}?", "How many payments for {x} on April 31?"),
        ("total", "How much did I pay for {x} {d}?", "How much did I pay for {x} on February 30?"),
        ("list", "Pull up the {i} entries {d}.", "Pull up the {i} entries on 2025-02-29."),
        ("first", "When did I first pay for {x} {d}?", "What time did I first pay for {x} {d}?"),
        ("latest", "When did I last pay for {x} {d}?", "When did I last pay for {x} on a public holiday?"),
        ("exists", "Any {i} charges {d}?", "Any {i} charges before sunrise {d}?"),
        ("largest", "Biggest {i} expense {d}?", "Biggest {i} expense since my birthday?"),
        ("total", "Total spent on {x} {d}?", "Total spent on {x} between 9 and 11 am {d}?"),
    ],
}

OPENINGS = {
    "total": ("What's my overall spend on {x} {d}?", "My total for {x} {d}, please."),
    "count": ("How many times did I pay for {x} {d}?", "Count my {i} payments {d}."),
    "average": ("What's my average {i} payment {d}?", "Mean amount per transaction for {x} {d}?"),
    "list": ("Can I see all the {i} charges {d}?", "List what I paid for {x} {d}."),
    "exists": ("Did I have any {i} expenses {d}?", "Any purchases recorded for {x} {d}?"),
}

# Exactly the same follow-up is supported with a clear antecedent and
# unsupported in a new conversation. Keep both copies in one fold.
DEICTIC = [
    ("total", "How much went on those?"), ("total", "What did all of that cost?"),
    ("total", "Add up those payments for me."), ("list", "Show those charges individually."),
    ("list", "Can I see each of those transactions?"), ("list", "Which purchases made up that total?"),
    ("count", "How many were there in that period?"), ("count", "How many times did I pay for it?"),
    ("count", "Can you count those purchases?"), ("average", "How much was each of those on average?"),
    ("average", "What was the average of those payments?"), ("average", "Mean amount for that same item?"),
    ("first", "When did I make the first of those payments?"), ("first", "Which of those came first?"),
    ("first", "Earliest one of the bunch?"), ("latest", "What was the last of those charges?"),
    ("latest", "How much was the most recent of those?"), ("latest", "When did I last pay for it?"),
    ("largest", "Most expensive of those?"), ("largest", "Which of those payments was the highest?"),
    ("largest", "How much was the biggest one on that list?"), ("smallest", "What was the least I paid for it?"),
    ("smallest", "Find the lowest of those charges."), ("smallest", "Cheapest one on that list?"),
]


def article(item):
    return "the " + item if item in ("bus", "train") else item


def label(item):
    # Quote plural ledger labels when used as modifiers.
    return f'“{item}”' if item in ("eggs", "apples") else item


def answer(op, item, period, other=None):
    if op == "compare":
        return op, item, period, other, period
    if op == "total" and other:
        item += "," + other
    return op, item, period, "-", "-"


def opening(rng, op, item, period):
    text = rng.choice(OPENINGS[op]).format(x=article(item), i=label(item), d=DATES[period])
    return text, answer(op, item, period)


def contrast(rng, category, prompt, depth):
    op, accepted, unsupported = prompt
    choices = tuple(GOODS) if category in ("merchant", "quantity") else ITEMS
    item, other = rng.sample(choices, 2)
    periods = [p for p in DATES if p != "*" or not depth]
    if category in ("recurrence", "grouping"):
        periods = [p for p in periods if p not in ("today", "yesterday")]
    period = rng.choice(periods)
    context = []
    when = DATES[period]
    if depth:
        initial = rng.choice([key for key in OPENINGS if key != op])
        if depth == 1:
            context.append(opening(rng, initial, item, period))
        else:
            old = rng.choice([p for p in periods if p != period])
            context.append(opening(rng, initial, item, old))
            revision = rng.choice(["Now", "And", "How about", "Make that", "Try", "Same question but",
                                   "What about", "How does it look", "Can you check", "Let's try"])
            context.append((f"{revision} {when}?", answer(initial, item, period)))
        period_name = {"today": "day", "yesterday": "day", "last7": "period"}.get(period, when.split()[-1])
        when = rng.choice(["in that period", f"that {period_name}", f"that same {period_name}",
                           "over that same stretch", "for those dates", "then", "in that time"])
    fields = dict(i=label(item), j=label(other), x=article(item), y=article(other), d=when,
                  shop=rng.choice(["Linden Foods", "the station kiosk", "Mason's", "the supermarket"]),
                  name=rng.choice(["Maya", "Riley", "Dad", "my friend", "my cousin"]),
                  n=rng.choice(["8.50", "12", "20", "25", "35.75", "60"]))
    if category == "quantity":
        fields["units"], fields["unit"] = GOODS[item]
    target = answer(op, item, period, other if "{y}" in accepted or "{j}" in accepted else None)
    return (context + [(accepted.format(**fields), target)],
            context + [(unsupported.format(**fields), CLARIFY)])


def pairs():
    rng = Random(40138)
    used = set()

    def fresh(branches):
        # Allow repeated turns only inside a paired contrast.
        keys = {tuple(re.findall(r"\w+", text.casefold())) for turns in branches for text, _ in turns}
        if keys.isdisjoint(used):
            used.update(keys)
            return True
        return False

    for category, prompts in CONTRASTS.items():
        for index, prompt in enumerate(prompts):
            for depth in (0, 1, 1 + index % 2):
                for _ in range(500):
                    branches = contrast(rng, category, prompt, depth)
                    if fresh(branches):
                        yield branches
                        break
                else:
                    raise ValueError(f"Exhausted variants for {category} prompt {index}")
    for op, text in DEICTIC:
        for _ in range(500):
            item = rng.choice(ITEMS)
            period = rng.choice([p for p in DATES if p != "*"])
            previous = opening(rng, "total" if op == "list" else "list", item, period)
            branches = [previous, (text, answer(op, item, period))], [(text, CLARIFY)]
            if fresh(branches):
                yield branches
                break
        else:
            raise ValueError(f"Exhausted contexts for {text}")


def dialogues():
    rng = Random(73107)
    contrasts = list(pairs())
    rng.shuffle(contrasts)
    for index, branches in enumerate(contrasts, 1):
        for suffix, conversation in zip("ab", rng.sample(branches, 2), strict=True):
            yield f"bx{index:03d}_{suffix}", conversation


if __name__ == "__main__":
    for name, turns in dialogues():
        for text, frame in turns:
            print(name, text, *frame, sep="\t")
