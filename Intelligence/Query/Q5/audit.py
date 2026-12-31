"""Partition frozen Q5 errors and measure the incremental value of learned weights."""

from collections import Counter
from compare import DATASETS, GROUPS, read


def main():
    control = {r["corpus"]: r for r in read("q5/results.tsv") if r["variant"] == "correct"}
    rows = list(read("q5/coverage.tsv"))
    if list(control) != list(DATASETS) or [r["dataset"] for r in rows] != list(DATASETS):
        raise ValueError("Incomplete candidate audit")
    stats = {}
    for row in rows:
        name = row.pop("dataset")
        c = Counter({field: int(value) for field, value in row.items()})
        if (min(c.values()) < 0 or c["turns"] != DATASETS[name] or
                c["exact"] != int(control[name]["exact"]) or
                c["exact"] - c["guardExact"] != c["gains"] - c["losses"] or
                c["turns"] != c["exact"] + c["missingFirst"] + c["missingLater"] +
                c["declined"] + c["misranked"] + c["unsupported"]):
            raise ValueError(f"Inconsistent audit for {name}")
        stats[name] = c
    for group, datasets in GROUPS.items():
        stats[group] = sum((stats[key] for key in datasets), Counter())
    print("# Frozen Q5 candidate audit\n")
    print("This analysis was added after the model freeze. Replaying the selected model with its own "
          "history must reproduce each SQLite turn's recorded operation and match flags. "
          "The untrained control uses the first legal option and a separate history. "
          "Gains and losses count changes in exactness relative to that control.\n")
    print("| Dataset | Untrained exact | Trained exact | Gains | Losses | Missing first | Missing later | "
          "Declined | Misranked | Unsupported answered |")
    print("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    for name in (*GROUPS, *DATASETS):
        c = stats[name]
        print(f"| {name} | {c['guardExact']}/{c['turns']} | {c['exact']}/{c['turns']} | "
              f"{c['gains']} | {c['losses']} | {c['missingFirst']} | {c['missingLater']} | "
              f"{c['declined']} | {c['misranked']} | {c['unsupported']} |")
    print("\nThe last five columns partition all errors. Missing means the correct frame was absent from "
          "the final legal set, including guard rejections. First means the conversation was correct until "
          "then. Later means an earlier error occurred in that conversation, without attributing causality. "
          "Declined and misranked count cases where the required answer was available. "
          "Unsupported answered counts requests that needed clarification.")


if __name__ == "__main__":
    main()
