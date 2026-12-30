"""Cross-check replay counts, then report paired, whole-dialogue comparisons."""

from collections import Counter, defaultdict
import csv
import random

from prepare import EVAL, OUT, normalize

COUNTS = dict(Development=249, Holdout=160, Fresh=120, Unfamiliar=100, Legacy=19, Locked=120, Blind=180)
MODES = ("current", "learned", "hybrid")


def read(path):
    with (OUT / path).open(encoding="utf-8") as stream:
        yield from csv.DictReader(stream, delimiter="\t")


def percent(value, total):
    return f"{100 * value / total:.1f}%" if total else "—"


def paired_bounds(examples, reference):
    # Sampling a single follow-up loses its dependence on the earlier answers.
    groups = defaultdict(list)
    for row, original in zip(examples, reference, strict=True):
        groups[row["dialogue"]].append(int(row["exact"]) - int(original["exact"]))
    pairs = [(sum(group), len(group)) for group in groups.values()]
    rng = random.Random(902)
    estimates = []
    for _ in range(10000):
        deltas, lengths = zip(*rng.choices(pairs, k=len(pairs)))
        estimates.append(100 * sum(deltas) / sum(lengths))
    estimates.sort()
    return f"{estimates[249]:+.1f} to {estimates[9749]:+.1f} pp"


def check(rows, current, totals):
    assert len(rows) == totals["turns"]
    assert sum(int(r["exact"]) for r in rows) == totals["exact"]
    assert sum(r["expected"] == r["predicted"] for r in rows) == totals["operationExact"]
    assert len({r["dialogue"] for r in rows}) == totals["dialogues"]
    failed = {r["dialogue"] for r in rows if r["exact"] == "0"}
    assert totals["dialogues"] - len(failed) == totals["perfectDialogues"]
    assert totals["initialExact"] + totals["followupExact"] == totals["exact"]
    assert totals["correctClarifications"] + totals["correctlyAnswered"] == totals["exact"]
    assert totals["clarifications"] + totals["nonAnswers"] == totals["abstentions"]
    assert totals["abstentions"] + totals["wrongAnswers"] + totals["correctlyAnswered"] == len(rows)
    for row, previous in zip(rows, current, strict=True):
        for key in ("expected", "dialogue", "position"):
            assert row[key] == previous[key]
        exact = row["expected"] == row["predicted"] and row["items"] == row["dates"] == "1"
        assert exact == bool(int(row["exact"]))
    diff = Counter(int(a["exact"]) - int(b["exact"]) for a, b in zip(rows, current))
    assert (diff[1], diff[-1]) == (totals["wins"], totals["losses"])


def report():
    examples = defaultdict(list)
    for row in read("results.tsv.turns"):
        examples[row["corpus"], row["variant"]].append(row)
    sets = [(name, mode) for name in COUNTS for mode in MODES]
    scores = list(read("results.tsv"))
    assert [(s["corpus"], s["variant"]) for s in scores] == sets
    assert set(examples) == set(sets)

    # Overlap here concerns earlier tests only. prepare.py excludes every
    # normalized benchmark utterance from both training and validation.
    prior = set()
    for path in EVAL:
        texts = [normalize(line.split("\t")[1]) for line in path.read_text().splitlines()]
        if path.name == "Blind.tsv":
            blind = texts
        else:
            prior.update(texts)
    print("| Set | Route | Exact | Precision | Recall | Wrong | Follow-ups | Perfect dialogues | Wins / losses |")
    print("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    notes = []
    for result in scores:
        name, mode = result.pop("corpus"), result.pop("variant")
        s = {k: int(v) for k, v in result.items()}
        rows, current = examples[name, mode], examples[name, "current"]
        assert len(rows) == COUNTS[name]
        check(rows, current, s)
        good = s["correctlyAnswered"]
        precision = percent(good, good + s["wrongAnswers"])
        recall = percent(good, s["answerables"])
        follow = f"{s['followupExact']}/{s['followups']}" if s['followups'] else "—"
        print(f"| {name} | {mode} | {s['exact']}/{s['turns']} ({percent(s['exact'], s['turns'])}) "
              f"| {precision} | {recall} | {s['wrongAnswers']} | {follow} "
              f"| {s['perfectDialogues']}/{s['dialogues']} | {s['wins']} / {s['losses']} |")
        if name in ("Locked", "Blind"):
            wrong = [r for r in rows if r["predicted"] not in ("none", "clarify") and r["exact"] == "0"]
            assert len(wrong) == s["wrongAnswers"]
            detail = Counter("unsupported" if r["expected"] == "clarify" else
                             "operation" if r["predicted"] != r["expected"] else "scope" for r in wrong)
            notes.append(f"{name} {mode} wrong={dict(detail)}")
            if mode != "current":
                notes.append(f"Paired 95% bootstrap interval for exact turn gain: {paired_bounds(rows, current)}")
            if name == "Blind":
                novel = [int(r["exact"]) for text, r in zip(blind, rows, strict=True) if text not in prior]
                notes.append(f"Blind {mode} novel wording: {sum(novel)}/{len(novel)}")
    print("\n" + "\n".join(notes))


if __name__ == "__main__":
    report()
