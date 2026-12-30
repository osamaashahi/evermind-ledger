"""Contrastive training pairs for similar English turns with different edits."""

import augment as a


def dialogues():
    rng = a.random
    rng.seed(1881)
    choose = rng.choice
    # Keep the same context, vary the requested operation. In particular,
    # "last" can be a date modifier or a request for a single transaction.
    phrases = {
        "largest": ["the priciest", "the maximum", "the most expensive", "the biggest", "the costliest"],
        "smallest": ["the cheapest", "the smallest", "the least expensive", "the minimum", "the lowest"],
        "latest": ["the newest", "the most recent", "the last", "the latest"],
        "first": ["the oldest", "the earliest", "the first"],
        "average": ["the average", "the mean", "the average per transaction", "the average amount"],
        "count": ["a count", "the number of transactions", "a tally of payments"],
        "total": ["the sum", "the total", "the grand total", "the combined cost"],
        "list": ["the full list", "each individual payment", "every payment", "the breakdown"],
    }
    for _ in range(32):
        x, y, z = rng.sample(a.ITEMS, 3)
        d, e = rng.sample(list(a.DATES), 2)
        when = a.when(d)
        base = a.Query("list", x, d)
        opening = (f"Pull up my {x} transactions{when}.", base)
        for op, choices in phrases.items():
            question = choose(["Find", "How about", "Give me", "Can you get me", "And", "I need"])
            qual = choose(["", " for that period", " of those", " for " + x, " please"])
            yield [opening, (f"{question} {choose(choices)}{qual}?", a.Query(op, x, d))]
        total = a.Query("total", x, d)
        first = (f"My spend on {x}{when}?", total)
        linked = a.Query("compare", x, d, y, d)
        pair = (f"How does {x} stack up against {y}{when}?", linked)
        yield [pair, (choose(["What's the two put together?", "Give me their combined cost.",
                             "Sum both.", "How much for both in total?", "Add both up."]),
                      a.Query("total", x + "," + y, d))]
        yield [pair, (choose(["And", "How about", "Same comparison for"]) + a.when(e) + "?",
                      a.Query("compare", x, e, y, e))]
        yield [first, ("And " + y + "?", a.Query("total", y, d)),
               ("Both combined please.", a.Query("total", x + "," + y, d))]
        yield [first, ("Add in " + y + ".", a.Query("total", x + "," + y, d)),
               ("Just " + z + " now?", a.Query("total", z, d))]
        yield [first, (choose(["Put that up against", "Compare to", "Versus", "How about that vs",
                               "How does that stack up next to"]) + a.when(e) + "?",
                       a.Query("compare", x, d, x, e))]
        yield [(f"Compare {x}{when} with everything{when}.", a.Query("compare", x, d, "*", d))]
        yield [(f"Compare all spending{when} to {y}{when}.", a.Query("compare", "*", d, y, d))]
        yield [(f"Any {x} or {y} purchases{when}?", a.Query("exists", x + "," + y, d)),
               (choose(["How much for those in total?", "What did I spend for those?",
                        "What did it all cost?", "Total that up."]), a.Query("total", x + "," + y, d))]
        # Unsupported dimensions and related valid requests share vocabulary.
        for text in [f"Did somebody else get {x}{when}?", f"How much was it per unit of {x}{when}?",
                     f"Did Morgan buy {x}{when}?", f"How much was spent on {x} at the mall{when}?",
                     f"Who bought {x}{when}?", f"What percent of my expenses were {x}{when}?"]:
            yield [(text, a.CLARIFY)]


if __name__ == "__main__":
    for number, turns in enumerate(dialogues(), start=1):
        for line, query in turns:
            print(f"augc{number:04d}", line, *query, sep="\t")
