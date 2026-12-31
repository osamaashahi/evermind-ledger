"""Additional training contrasts for group, owner and period references."""

from random import Random

from boundaries import DATES, ITEMS, CLARIFY


def examples():
    rng = Random(73504)
    periods = [d for d in DATES if d not in {"*", "last7"}]
    names = ["two", "three", "four", "five"]
    roles = ["total", "list", "count", "largest", "smallest", "average", "first", "latest"]
    prompts = ["the sum", "the full list", "a count of payments", "the biggest one",
               "the cheapest one", "the average", "the earliest entry", "the latest purchase"]

    def q(metric, items, period):
        return metric, items, period, "-", "-"

    def pair(a, b, period):
        return "compare", a, period, b, period

    for i in range(100):
        n = i % len(names)
        selected = rng.sample(ITEMS, n + 2)
        a, b = selected[:2]
        period = rng.choice(periods)
        date = DATES[period]
        key = ",".join(selected)
        label = ", ".join(selected[:-1]) + " and " + selected[-1]
        j = rng.randrange(len(roles))
        group = rng.choice(["those", "the same", "all", "these"])
        yield [(f"List payments for {label} {date}.", q("list", key, period)),
               (f"Can I get {prompts[j]} for {group} {names[n]}?", q(roles[j], key, period)),
               (f"Did I pay for {b} as well in that period?", q("exists", b, period))]

        first = f"Compare spending on {a} vs {b} {date}."
        order = rng.choice([f"Can you put {b} first, {a} second?",
                            f"{b} on the left and {a} on the right please.",
                            f"Swap the order to {b} versus {a}."])
        owner = rng.choice(["Jordan", "Chris", "Pat", "Alex", "Casey", "my colleague"])
        yield [(first, pair(a, b, period)), (order, pair(b, a, period)),
               (f"What about {owner}'s {b} instead?", CLARIFY)]

        reset = rng.choice(["entire history", "full ledger", "whole history", "entire ledger", "full history"])
        yield [(f"What did I spend on {a} {date}?", q("total", a, period)),
               (f"Now {prompts[j]} across my {reset} for {a}.", q(roles[j], a, "*"))]


if __name__ == "__main__":
    for number, dialogue in enumerate(examples()):
        for text, label in dialogue:
            print(f"ref{number:03d}", text, *label, sep="\t")
