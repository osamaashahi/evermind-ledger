"""Paired Q2 replay on the original question suites and new independent set."""

from collections import Counter, defaultdict
from pathlib import Path
import sys

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
from report import COUNTS, MODES, check, paired_bounds, percent, read
from prepare import EVAL, OUT, normalize, utterances

DATASETS = {**COUNTS, "Independent": 180}
ROUTES = (*MODES, "verified")
REFERENCE = "hybrid"
HERE = Path(__file__).resolve().parent


def describe(name, route, s):
    good, wrong = s["correctlyAnswered"], s["wrongAnswers"]
    precision = percent(good, good + wrong)
    recall = percent(good, s["answerables"])
    exact = percent(s["exact"], s["turns"])
    followups = f"{s['followupExact']}/{s['followups']}" if s["followups"] else "—"
    return (f"| {name} | {route} | {s['exact']}/{s['turns']} ({exact}) | {precision} | {recall} "
            f"| {wrong} | {s['missedAnswers']} | {s['correctClarifications']}/{s['expectedClarifications']} "
            f"| {followups} | {s['perfectDialogues']}/{s['dialogues']} |")


def main():
    previous = (HERE.parent / "results.tsv").read_text().splitlines()
    actual = (OUT / "q2" / "results.tsv").read_text().splitlines()
    unchanged = [r for r in actual if not r.startswith("Independent\t") and "\tverified\t" not in r]
    if previous != unchanged:
        raise ValueError("Shipped parser or Q1 baselines changed on a previous set")

    samples = defaultdict(list)
    for row in read("q2/results.tsv.turns"):
        samples[row["corpus"], row["variant"]].append(row)
    expected = [(c, m) for c in DATASETS for m in ROUTES]
    scores = list(read("q2/results.tsv"))
    assert list(samples) == expected == [(r["corpus"], r["variant"]) for r in scores]
    table = ["| Dataset | Route | Exact turns | Precision | Recall | Wrong | Missed | Clarified correctly | Follow-ups | Perfect chats |",
             "| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"]
    totals = defaultdict(Counter)
    for s in scores:
        name, mode = s.pop("corpus"), s.pop("variant")
        counts = {key: int(value) for key, value in s.items()}
        rows = samples[name, mode]
        assert len(rows) == DATASETS[name]
        check(rows, samples[name, "current"], counts)
        errors = [r for r in rows if r["exact"] == "0" and r["predicted"] not in {"none", "clarify"}]
        assert len(errors) == counts["wrongAnswers"]
        totals["all", mode].update(counts)
        if name != "Independent":
            totals["previous", mode].update(counts)
        table.append(describe(name, mode, counts))
    for group in ("previous", "all"):
        for mode in ROUTES:
            table.append(describe(group, mode, totals[group, mode]))
    print("\n".join(table))

    print("\n| Q2 vs Q1 hybrid | Gained | Lost | Paired 95% interval for exact-turn change |")
    print("| --- | ---: | ---: | ---: |")
    for name in DATASETS:
        rows, prior = samples[name, "verified"], samples[name, REFERENCE]
        delta = Counter(int(r["exact"]) - int(p["exact"]) for r, p in zip(rows, prior, strict=True))
        print(f"| {name} | {delta[1]} | {delta[-1]} | {paired_bounds(rows, prior)} |")

    print("\n## Incorrect answers by cause\n")
    print("| Route | Unsupported | Wrong operation | Correct operation with wrong items or dates |")
    print("| --- | ---: | ---: | ---: |")
    for mode in ROUTES:
        errors = Counter()
        for name in DATASETS:
            for row in samples[name, mode]:
                if row["predicted"] in ("none", "clarify") or row["exact"] == "1":
                    continue
                errors["unsupported" if row["expected"] == "clarify" else
                       "operation" if row["expected"] != row["predicted"] else "scope"] += 1
        print(f"| {mode} | {errors['unsupported']} | {errors['operation']} | {errors['scope']} |")

    old = set().union(*(utterances(p.read_text().splitlines()) for p in EVAL))
    texts = [normalize(row.split("\t")[1]) for row in (HERE / "Independent.tsv").read_text().splitlines()]
    print("\n## Independent turns with new wording\n")
    for mode in ROUTES:
        rows = samples["Independent", mode]
        exact = [int(r["exact"]) for t, r in zip(texts, rows, strict=True) if t not in old]
        print(f"- {mode} scored {sum(exact)}/{len(exact)}")


if __name__ == "__main__":
    main()
