"""Verify and summarize paired Q3 replays. Write Markdown to stdout only."""

from collections import Counter, defaultdict
import csv
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from Q2.compare import DATASETS as PREVIOUS, ROUTES as BASELINES
from prepare import EVAL, OUT, normalize, utterances
from report import check, paired_bounds, percent, read

DATASETS = {**PREVIOUS, "Novel": 180, "Public": 150}
ROUTES = (*BASELINES, "joint")
GROUPS = {
    "Previous eight": tuple(PREVIOUS),
    "All synthetic": (*PREVIOUS, "Novel"),
    "Combined": tuple(DATASETS),
}


def verify_baselines():
    # Preserve exact row bytes, including order, column names and line endings.
    old = (HERE.parent / "Q2" / "results.tsv").read_bytes()
    actual = (OUT / "q3" / "results.tsv").read_bytes().splitlines(keepends=True)
    previous = [r for r in actual if not r.startswith((b"Novel\t", b"Public\t"))
                and b"\tjoint\t" not in r]
    if b"".join(previous) != old:
        raise ValueError("Previous replay differs from the published Q2 results")


def error_counts(rows):
    errors = Counter()
    for row in rows:
        if row["predicted"] in ("none", "clarify") or row["exact"] == "1":
            continue
        if row["expected"] == "clarify":
            errors["unsupported"] += 1
        elif row["predicted"] != row["expected"]:
            errors["operation"] += 1
        elif row["items"] == "0" and row["dates"] == "0":
            errors["both"] += 1
        else:
            errors["items" if row["items"] == "0" else "dates"] += 1
    return errors


def validated():
    verify_baselines()
    samples = defaultdict(list)
    for row in read("q3/results.tsv.turns"):
        samples[row["corpus"], row["variant"]].append(row)
    scores = list(read("q3/results.tsv"))
    expected = [(c, m) for c in DATASETS for m in ROUTES]
    if list(samples) != expected or [(r["corpus"], r["variant"]) for r in scores] != expected:
        raise ValueError("Incomplete or misordered Q3 replay")
    counts, errors = defaultdict(Counter), defaultdict(Counter)
    for score in scores:
        name, route = score.pop("corpus"), score.pop("variant")
        s = Counter({key: int(value) for key, value in score.items()})
        rows = samples[name, route]
        assert len(rows) == DATASETS[name]
        check(rows, samples[name, "current"], s)
        wrong = error_counts(rows)
        assert wrong.total() == s["wrongAnswers"]
        assert sum(r["expected"] != "clarify" for r in rows) == s["answerables"]
        assert sum(r["expected"] == r["predicted"] == "clarify" for r in rows) == s["correctClarifications"]
        assert sum(r["expected"] != "clarify" and r["predicted"] in ("none", "clarify")
                   for r in rows) == s["missedAnswers"]
        counts[name, route], errors[name, route] = s, wrong
        for group, members in GROUPS.items():
            if name in members:
                counts[group, route].update(s)
                errors[group, route].update(wrong)
    return samples, counts, errors


def fraction(n, total):
    return f"{n}/{total}" if total else "—"


def results(title, names, counts):
    print(f"\n## {title}\n")
    print("| Dataset | Route | Exact turns | Correct answers | Precision | Recall | Wrong | Missed | "
          "Correct clarifications | Follow-ups | Perfect chats |")
    print("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    for name in names:
        for route in ROUTES:
            s = counts[name, route]
            good, wrong = s["correctlyAnswered"], s["wrongAnswers"]
            print(f"| {name} | {route} | {s['exact']}/{s['turns']} ({percent(s['exact'], s['turns'])}) "
                  f"| {fraction(good, s['answerables'])} | {percent(good, good + wrong)} "
                  f"| {percent(good, s['answerables'])} | {wrong} | {s['missedAnswers']} "
                  f"| {fraction(s['correctClarifications'], s['expectedClarifications'])} "
                  f"| {fraction(s['followupExact'], s['followups'])} "
                  f"| {fraction(s['perfectDialogues'], s['dialogues'])} |")


def paired(samples):
    print("\n## Q3 compared with Q2 on the same conversations\n")
    print("Intervals use 10,000 paired bootstrap draws of whole conversations within each dataset. "
          "Changes are in percentage points.\n")
    print("| Dataset | Gained | Lost | Exact-turn change | Paired 95% interval |")
    print("| --- | ---: | ---: | ---: | ---: |")
    for name in DATASETS:
        current, prior = samples[name, "joint"], samples[name, "verified"]
        shifts = Counter(int(a["exact"]) - int(b["exact"]) for a, b in zip(current, prior, strict=True))
        change = 100 * (shifts[1] - shifts[-1]) / len(current)
        print(f"| {name} | {shifts[1]} | {shifts[-1]} | {change:+.1f} pp | {paired_bounds(current, prior)} |")


def novel_wording(samples):
    earlier = [*EVAL, HERE.parent / "Q2" / "Independent.tsv"]
    old = set().union(*(utterances(path.read_text(encoding="utf-8").splitlines()) for path in earlier))
    words = [normalize(line.split("\t")[1]) for line in (HERE / "Novel.tsv").read_text(encoding="utf-8").splitlines()]
    print("\n## Novel turns without repeated wording\n")
    print("Exclude turns matching one of the previous eight sets after case and punctuation normalization. "
          "Keep preceding turns in the conversation history.\n")
    for route in ROUTES:
        exact = [int(r["exact"]) for t, r in zip(words, samples["Novel", route], strict=True) if t not in old]
        print(f"- {route} scored {fraction(sum(exact), len(exact))}")


def public_details(samples):
    """Show answerable and unsupported slices by annotation and prior intent exposure."""
    with (HERE / "trace.tsv").open(encoding="utf-8") as stream:
        trace = list(csv.DictReader(stream, delimiter="\t"))
    by_reason, by_exposure = defaultdict(list), defaultdict(list)
    for i, source in enumerate(trace):
        by_reason[source["decision"]].append(i)
        label = "No prior intent match" if source["intent_v2_id"] == "-" else "Earlier intent " + source["split"]
        by_exposure[label].append(i)
    route_names = " | ".join(ROUTES)
    for title, groups in [("Public questions by annotation", by_reason),
                          ("Public questions by earlier V2 intent use", by_exposure)]:
        print(f"\n## {title}\n")
        print("Each route shows exact turns. The answerable column counts questions that need a financial answer.\n")
        print(f"| Group | Answerable | {route_names} |")
        print("| --- |" + " ---: |" * (1 + len(ROUTES)))
        for label, indexes in sorted(groups.items()):
            refs = [samples["Public", "current"][i] for i in indexes]
            count = sum(r["expected"] != "clarify" for r in refs)
            results = [fraction(sum(int(samples["Public", route][i]["exact"]) for i in indexes), len(indexes))
                       for route in ROUTES]
            print(f"| {label} | {count} | " + " | ".join(results) + " |")


def main():
    samples, counts, errors = validated()
    print("# Q3 query evaluation\n")
    print("The routes are the app (current), Q1 alone (learned), Q1 hybrid (hybrid), Q2 (verified) and Q3 (joint). "
          "Exact turns include appropriate clarifications. Correct answers and recall use answerable questions "
          "as the denominator. Precision uses all answers given.")
    results("Human-written single-turn questions", ["Public"], counts)
    results("New synthetic conversations", ["Novel"], counts)
    results("Earlier synthetic datasets", PREVIOUS, counts)
    results("Totals across fixtures", GROUPS, counts)
    paired(samples)
    print("\n## Incorrect answers by cause\n")
    print("Operation errors take precedence over item and date errors. Each incorrect answer appears once.\n")
    print("| Dataset | Route | Unsupported | Wrong operation | Items only | Dates only | Items and dates |")
    print("| --- | --- | ---: | ---: | ---: | ---: | ---: |")
    for name in ("Public", "Novel", *GROUPS):
        for route in ROUTES:
            e = errors[name, route]
            print(f"| {name} | {route} | {e['unsupported']} | {e['operation']} "
                  f"| {e['items']} | {e['dates']} | {e['both']} |")
    public_details(samples)
    novel_wording(samples)


if __name__ == "__main__":
    main()
