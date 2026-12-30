"""Print deterministic synthetic spending dialogues as headerless training TSV."""

import re
from random import Random
from typing import NamedTuple


ITEMS = ("coffee", "tea", "milk", "bread", "yogurt", "bus", "train", "fuel",
         "lunch", "dinner", "rent", "eggs", "milk powder", "apples", "parking")
DATES = {
    "today": ("today",), "yesterday": ("yesterday",),
    "thisWeek": ("this week",), "lastWeek": ("last week",),
    "thisMonth": ("this month",), "lastMonth": ("last month",),
    "thisYear": ("this year",), "last7": ("the last seven days", "the past 7 days"),
}

# {on}, {for_} and {when} include their leading space when the scope is explicit.
QUESTIONS = {
    "total": ("How much did I spend{on}{when}?", "Add up my payments{for_}{when}.",
              "What did I spend{on}{when} in total?", "Total spending{on}{when}?",
              "What did my payments{for_}{when} come to?", "What was my total{for_}{when}?"),
    "count": ("How many payments did I make{for_}{when}?", "Count my payments{for_}{when}.",
              "How often did I pay{for_}{when}?", "Number of payments{for_}{when}?",
              "How many times did I pay{for_}{when}?", "Count the transactions{for_}{when}."),
    "first": ("When did I first pay{for_}{when}?", "Show my first payment{for_}{when}.",
              "What was my earliest expense{for_}{when}?", "First transaction{for_}{when}?",
              "Find my earliest payment{for_}{when}.", "How much was my first payment{for_}{when}?"),
    "latest": ("When was my last payment{for_}{when}?", "Most recent expense{for_}{when}?",
               "Find my latest transaction{for_}{when}.", "Show me the last charge{for_}{when}.",
               "Show my most recent payment{for_}{when}.", "How much was my last payment{for_}{when}?"),
    "largest": ("What was my biggest expense{for_}{when}?", "Show my largest payment{for_}{when}.",
                "What's the most I paid{for_} in one go{when}?", "Highest single charge{for_}{when}?",
                "Find the largest transaction{for_}{when}.", "Which payment{for_}{when} was highest?"),
    "smallest": ("Find the smallest transaction{for_}{when}.", "Lowest single charge{for_}{when}?",
                 "Show my smallest payment{for_}{when}.", "Which payment{for_}{when} was lowest?",
                 "What was my lowest expense{for_}{when}?", "What's the least I paid{for_} in one go{when}?"),
    "average": ("Average payment{for_}{when}?", "What was the mean transaction amount{for_}{when}?",
                "How much did I pay{for_} on average{when}?", "Average spend per purchase{on}{when}?",
                "Find my average payment{for_}{when}.", "On average, how much was each payment{for_}{when}?"),
    "list": ("Show every payment{for_}{when}.", "List my transactions{for_}{when}.",
             "Can I see each expense{for_}{when}?", "Show me all the charges{for_}{when}.",
             "Which payments did I make{for_}{when}?", "Give me a list of expenses{for_}{when}."),
    "exists": ("Did I pay{for_}{when}?", "Any transactions{for_}{when}?",
               "Did I spend anything{on}{when}?", "Do I have any payments{for_}{when}?",
               "Were there any expenses{for_}{when}?", "Did I make any payments{for_}{when}?"),
}
FOLLOW_UPS = {
    "total": ("What's the total?", "Add up the payments.", "How much altogether?", "Total spend?", "And the sum?"),
    "count": ("How many times?", "How many payments?", "Count them.", "And the purchase count?", "How many were there?"),
    "first": ("When was the first one?", "Show the earliest.", "Which came first?", "And the first payment?"),
    "latest": ("When was the last one?", "Show the latest.", "Which was most recent?", "And the last payment?"),
    "largest": ("Which was the biggest?", "Show the highest payment.", "Largest one?", "What was the most I paid at once?"),
    "smallest": ("Which was the smallest?", "Show the lowest payment.", "Smallest one?", "And the minimum?"),
    "average": ("What's the average?", "How much each time on average?", "Mean payment?", "And the average per purchase?"),
    "list": ("List them.", "Show each one.", "Can I see the individual payments?", "Give me the full list."),
    "exists": ("Any payments at all?", "Did I spend anything?", "Were there any?", "Did I make a payment?"),
}


class Query(NamedTuple):
    operation: str
    items: str
    period: str
    comparison_items: str = "-"
    comparison_period: str = "-"


CLARIFY = Query("clarify", "-", "-")
random = Random()
pick = random.choice


def other(options, *excluded):
    return pick([x for x in options if x not in excluded])


def names(items):
    parts = items.split(",")
    if len(parts) == 1:
        return items
    return ", ".join(parts[:-1]) + " and " + parts[-1]


def articles(line):
    return re.sub(r"\b(bus|train)\b", lambda m: ("The " if m.start() == 0 else "the ") + m[0].lower(),
                  line, flags=re.IGNORECASE)


def date(period):
    return pick(DATES[period]) if period != "*" else "all time"


def when(period):
    if period == "*":
        return ""
    return (" over " if period == "last7" else " ") + date(period)


def render(template, items, period):
    topic = names(items) if items != "*" else ""
    return template.format(on=topic and " on " + topic, for_=topic and " for " + topic,
                           when=when(period))


def scope():
    size = pick((0, 0, 1, 1, 1, 1, 1, 1, 2, 2, 3))
    return ",".join(random.sample(ITEMS, size)) or "*"


def start():
    items = scope()
    period = pick((*DATES, "*", "*"))
    if random.randrange(6):
        op = pick((*QUESTIONS, "total"))
        return render(pick(QUESTIONS[op]), items, period), Query(op, items, period)

    left, right = random.sample(ITEMS, 2)
    a, b = random.sample(tuple(DATES), 2)
    kind = pick(("items", "dates", "both"))
    if kind == "items":
        suffix = when(period)
        line = pick((f"Compare spending on {left} and {right}{suffix}.",
                     f"Did I spend more on {left} or {right}{suffix}?",
                     f"Which cost more{suffix}, {left} or {right}?",
                     f"{left.capitalize()} vs {right}{suffix}. How do the totals compare?"))
        return line, Query("compare", left, period, right, period)
    if kind == "dates":
        topic = "" if items == "*" else " on " + names(items)
        line = pick((f"Compare my spending{topic}{when(a)} with {date(b)}.",
                     f"Did I spend more{topic}{when(a)} or{when(b)}?",
                     f"Spending{topic}, {date(a)} versus {date(b)}?"))
        return line, Query("compare", items, a, items, b)
    line = pick((f"Compare what I spent on {left}{when(a)} with what I spent on {right}{when(b)}.",
                 f"Did I spend more on {left}{when(a)} or on {right}{when(b)}?",
                 f"Compare the totals for {left}{when(a)} and {right}{when(b)}."))
    return line, Query("compare", left, a, right, b)


def edit_comparison(q):
    _, left, a, right, b = q
    change = pick(("swap", "focus", "items", "dates"))
    if change == "swap":
        line = pick(("Reverse the comparison.", "Swap the two.", "Other way around, please."))
        return line, Query("compare", right, b, left, a)
    if change == "focus":
        side, items, period = pick((("first", left, a), ("second", right, b)))
        op, line = pick((("count", f"How many payments made up the {side} total?"),
                         ("list", f"Show the payments behind the {side} total."),
                         ("total", f"Just the {side} total, please.")))
        return line, Query(op, items, period)
    if change == "items":
        item = other(ITEMS, *left.split(","), *right.split(","))
        if left == right:
            return f"Compare those same periods for {item}.", Query("compare", item, a, item, b)
        if random.getrandbits(1):
            return f"Replace {names(left)} with {item}.", q._replace(items=item)
        return f"Use {item} instead of {names(right)}.", q._replace(comparison_items=item)
    period = other(DATES, a, b)
    if a == b:
        return f"Compare those two{when(period)}.", Query("compare", left, period, right, period)
    if random.getrandbits(1):
        return f"Change {date(a)} to {date(period)}.", q._replace(period=period)
    return f"Use {date(period)} instead of {date(b)}.", q._replace(comparison_period=period)


def follow(q):
    if q.operation == "compare":
        return edit_comparison(q)
    parts = [] if q.items == "*" else q.items.split(",")
    item = other(ITEMS, *parts)
    period = other(DATES, q.period)
    choices = ["metric", "metric", "date", "date", "item", "both"]
    if q.period != "*":
        choices.append("all dates")
    if parts:
        choices.append("all items")
    if 0 < len(parts) < 3:
        choices.extend(["add", "add"])
    if len(parts) > 1:
        choices.extend(["remove", "remove", "only"])
    if q.operation == "total":
        choices.extend(["compare items"] * 4 if parts else [])
        choices.extend(["compare dates"] * 4 if q.period != "*" else [])
    change = pick(choices)
    if change == "compare items":
        line = pick((f"Compare that with {item}.", f"How does that compare to spending on {item}?",
                     f"Did I spend more than I did on {item}?"))
        return line, Query("compare", q.items, q.period, item, q.period)
    if change == "compare dates":
        line = pick((f"Compare that to {date(period)}.", f"Was that more than {date(period)}?",
                     f"How does it compare with {date(period)}?"))
        return line, Query("compare", q.items, q.period, q.items, period)
    if change == "metric":
        op = other(QUESTIONS, q.operation)
        return pick(FOLLOW_UPS[op]), q._replace(operation=op)
    if change == "date":
        label = date(period)
        line = pick((f"And {label}?", f"How about {label}?", f"{label.capitalize()} instead.",
                     f"Do the same for {label}.", f"What about {label}?", f"Now {label}, please."))
        return line, q._replace(period=period)
    if change == "all dates":
        line = pick(("And for all time?", "Across all dates, please.", "Remove the date filter.",
                     "Same question for my entire history."))
        return line, q._replace(period="*")
    if change == "all items":
        line = pick(("Include all items.", "Now for everything.", "Remove the item filter.",
                     "What about all my expenses?"))
        return line, q._replace(items="*")
    if change == "add":
        line = pick((f"Include {item} too.", f"Add {item} as well.", f"Also include {item}.",
                     f"With {item} included?", f"Include {item} as well, please."))
        return line, q._replace(items=q.items + "," + item)
    if change == "remove":
        old = pick(parts)
        parts.remove(old)
        line = pick((f"Leave out {old}.", f"Without {old}?", f"Exclude {old}.", f"Drop {old} from that."))
        return line, q._replace(items=",".join(parts))
    if change == "only":
        item = pick(parts)
        return pick((f"Just {item}?", f"Only {item}, please.")), q._replace(items=item)
    suffix = when(period) if change == "both" else ""
    line = pick((f"And just {item}{suffix}?", f"Same question for {item}{suffix}.",
                 f"How about {item}{suffix}?", f"Now just {item}{suffix}."))
    return line, q._replace(items=item, period=period if suffix else q.period)


# Each pair covers explicit questions and requests that depend on prior context.
UNSUPPORTED = (
    (("Who paid{for_}{when}?", "Did Alex cover the cost{for_}{when}?",
      "Which of us paid{for_}{when}?", "How much did Sam spend{on}{when}?"),
     ("Who paid?", "Which of us covered it?", "Was that Alex or me?",
      "How much did Sam pay?", "Which person made those payments?", "Just Alex's payments.")),
    (("How much is left in my budget{for_}?", "Did I go over budget{on}{when}?",
      "What was my spending limit{for_}{when}?", "Was I within budget{for_}{when}?"),
     ("Over budget?", "Did I stay under my limit?", "And my remaining budget?",
      "What's left to spend?", "What percent of my budget did I use?", "How much over budget was I?")),
    (("Where did I pay{for_}{when}?", "Which merchant did I pay{for_}{when}?",
      "Show payments{for_} by merchant{when}.", "Which businesses did I pay{for_}{when}?"),
     ("Which merchant?", "Where did I pay?", "Break it down by store.",
      "Which shop was that?", "Group those by merchant.", "Which business took the payment?")),
    (("Did I pay{for_} in cash{when}?", "How much did I spend{on} by card{when}?",
      "Which card did I use{for_}{when}?", "Show cash payments{for_}{when}."),
     ("Cash or card?", "Which card did I use?", "Just the cash payments.",
      "Only debit card payments, please.", "How did I pay?", "Was that by credit card?")),
    (("How much did I spend{on} before noon{when}?", "Show payments{for_} after 6 pm{when}.",
      "What time did I pay{for_}{when}?", "Did I pay{for_} before 9 am{when}?"),
     ("Just in the mornings.", "What time was that?", "Only after 5 pm.",
      "And before noon?", "Any in the evening?", "What about between 2 and 4 pm?")),
    (("Give me the total and average{for_}{when}.", "Show both the first and last payments{for_}{when}.",
      "What's the count and total{for_}{when}?", "Show my highest and lowest payments{for_}{when}."),
     ("Count and total, please.", "Give me the first and last.", "Both the minimum and maximum?",
      "What's the total and average?", "List them and find the mean.", "Show the biggest and the latest.")),
    (("What would I spend{on} if prices doubled?", "What if I stopped paying{for_}?",
      "How much would I save{on} with a discount?", "What if I'd spent half as much{on}{when}?"),
     ("What if prices went up?", "And with a 10% discount?", "What if I'd paid double?",
      "Suppose I cut that in half?", "If I skipped one payment?", "How much could I save by spending less?")),
    (("What will I spend{on} tomorrow?", "Predict next week's spending{on}.",
      "Will I pay{for_} next month?", "How much will I need{for_} next year?"),
     ("And tomorrow?", "What about next week?", "Same for next month.",
      "Next year instead?", "Forecast the next seven days.", "How much will I spend tomorrow?")),
)
QUANTITIES = ("cups of coffee", "cups of tea", "liters of milk", "loaves of bread",
              "tubs of yogurt", "liters of fuel", "cartons of eggs", "bags of milk powder",
              "kilos of apples")


def dialogues():
    random.seed(72419)
    openings = set()
    result = []
    for length in (2, 3, 4, 3, 4) * 82:
        turns = []
        while len(turns) < length:
            line, q = follow(turns[-1][1]) if turns else start()
            line = articles(line)
            if not turns and line in openings:
                continue
            if any(line == prev or q == state for prev, state in turns):
                continue
            turns.append((line, q))
        openings.add(turns[0][0])
        result.append(turns)

    contextual = [turns for turns in result if turns[-1][1].operation != "compare"]
    random.shuffle(contextual)
    for standalone, replies in UNSUPPORTED:
        for reply in replies * 3:
            contextual.pop().append((reply, CLARIFY))
        for _ in range(14):
            while True:
                line = articles(render(pick(standalone), pick(ITEMS), pick(tuple(DATES))))
                if line not in openings:
                    openings.add(line)
                    result.append([(line, CLARIFY)])
                    break
    # Units of goods differ from the number of transactions.
    for unit, period in random.sample([(u, d) for u in QUANTITIES for d in DATES], 32):
        line = pick((f"How many {unit} did I buy{when(period)}?",
                     f"How many {unit} did I get{when(period)}?",
                     f"Number of {unit} purchased{when(period)}?"))
        result.append([(line, CLARIFY)])
    random.shuffle(result)
    return result


if __name__ == "__main__":
    for number, turns in enumerate(dialogues(), start=1):
        for line, query in turns:
            print(f"aug{number:04d}", line, *query, sep="\t")
