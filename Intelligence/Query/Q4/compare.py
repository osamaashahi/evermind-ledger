"""Validate Q4 SQLite replay counts and write the paired comparison to stdout."""

from collections import Counter, defaultdict
from pathlib import Path
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from prepare import EVAL, OUT, normalize, utterances
from Q3.compare import DATASETS as PREVIOUS, ROUTES as BASELINES, error_counts, fraction
from report import check, paired_bounds, read

DATASETS = {**PREVIOUS, "Recovery": 200}
ROUTES = (*BASELINES, "raw", "guardedRaw", "forget", "recover")
GROUPS = {"Previous ten": tuple(PREVIOUS), "All eleven": tuple(DATASETS)}
ABSTAIN = {"none", "clarify"}


def verify_baselines():
    """Ensure the fifty published rows and twenty standalone scores match."""
    old = HERE.parent / "Q3"
    replay = (OUT / "q4/results.tsv").read_bytes().splitlines(keepends=True)

    def subset(lines, routes):
        keys = {(c.encode(), m.encode()) for c in PREVIOUS for m in routes}
        return [lines[0]] + [r for r in lines[1:] if tuple(r.split(b"\t", 2)[:2]) in keys]

    if b"".join(subset(replay, BASELINES)) != (old / "results.tsv").read_bytes():
        raise ValueError("Previous replay differs from Q3/results.tsv")

    # In Q3's exploratory study the last two columns counted changes relative
    # to Q2. Here every route's wins and losses use the app as its reference.
    def standalone(lines):
        return [r.rsplit(b"\t", 2)[0] for r in subset(lines, ("raw", "guardedRaw"))]

    prior = (old / "ablations.tsv").read_bytes().splitlines(keepends=True)
    if standalone(replay) != standalone(prior):
        raise ValueError("Standalone Q3 controls differ from Q3/ablations.tsv")


def validated():
    verify_baselines()
    samples = defaultdict(list)
    for row in read("q4/results.tsv.turns"):
        samples[row["corpus"], row["variant"]].append(row)
    scores = list(read("q4/results.tsv"))
    expected = [(c, m) for c in DATASETS for m in ROUTES]
    if list(samples) != expected or [(r["corpus"], r["variant"]) for r in scores] != expected:
        raise ValueError("Incomplete or misordered Q4 replay")
    counts, errors = defaultdict(Counter), defaultdict(Counter)
    for score in scores:
        name, route = score.pop("corpus"), score.pop("variant")
        s = Counter({k: int(v) for k, v in score.items()})
        rows = samples[name, route]
        assert len(rows) == DATASETS[name]
        check(rows, samples[name, "current"], s)
        wrong = error_counts(rows)
        assert wrong.total() == s["wrongAnswers"]
        assert sum(r["predicted"] == "clarify" for r in rows) == s["clarifications"]
        assert sum(r["expected"] == "clarify" for r in rows) == s["expectedClarifications"]
        assert sum(r["expected"] == r["predicted"] == "clarify" for r in rows) == s["correctClarifications"]
        assert sum(r["expected"] != "clarify" for r in rows) == s["answerables"]
        assert sum(r["expected"] != "clarify" and r["predicted"] in ABSTAIN for r in rows) == s["missedAnswers"]
        assert sum(r["position"] != "0" for r in rows) == s["followups"]
        assert sum(int(r["exact"]) for r in rows if r["position"] != "0") == s["followupExact"]
        counts[name, route], errors[name, route] = s, wrong
        for group, members in GROUPS.items():
            if name in members:
                counts[group, route].update(s)
                errors[group, route].update(wrong)
    return samples, counts, errors


def pct(n, d):
    return f"{100 * n / d:.2f}%" if d else "—"


def results(title, names, counts):
    print(f"\n## {title}\n")
    print("| Dataset | Route | Exact turns | Correct answers | Precision | Recall | Wrong | Missed | "
          "Correct clarifications | Follow-ups | Perfect chats |")
    print("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    for name in names:
        for route in ROUTES:
            s = counts[name, route]
            good, wrong = s["correctlyAnswered"], s["wrongAnswers"]
            print(f"| {name} | {route} | {s['exact']}/{s['turns']} ({pct(s['exact'], s['turns'])}) "
                  f"| {fraction(good, s['answerables'])} | {pct(good, good + wrong)} "
                  f"| {pct(good, s['answerables'])} | {wrong} | {s['missedAnswers']} "
                  f"| {fraction(s['correctClarifications'], s['expectedClarifications'])} "
                  f"| {fraction(s['followupExact'], s['followups'])} "
                  f"| {fraction(s['perfectDialogues'], s['dialogues'])} |")


def repairs(samples):
    # Select fixed pairs from the protocol, independently of whether any
    # particular route actually clarified. Positions in the replay start at 0.
    rows = samples["Recovery", "current"]
    assert [(int(r["dialogue"]), int(r["position"])) for r in rows] == [divmod(i, 4) for i in range(200)]
    indexes = []
    for start in range(0, 38 * 4, 4):
        i, = [j for j in range(start, start + 4) if rows[j]["expected"] == "clarify"]
        assert i < start + 3 and rows[i+1]["expected"] != "clarify"
        indexes.append(i)
    print("\n## Recovery after a required clarification\n")
    print("The same 38 pairs from r01–r38 are scored for every route. A correct repair requires an exact "
          "answer on the second turn of the pair. Both correct also requires explicit clarification on the "
          "preceding turn. The final four columns split exact repairs by type. See [the protocol](Recovery.md).\n")
    print("| Route | Clarified first | Exact repair | Both correct | Wrong repair answer | Deferred repair | "
          "Time | Filter withdrawal | Operation | Comparison |")
    print("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    for route in ROUTES:
        rows = samples["Recovery", route]
        first = [int(rows[i]["exact"]) for i in indexes]
        after = [int(rows[i+1]["exact"]) for i in indexes]
        both = sum(a * b for a, b in zip(first, after, strict=True))
        missed = sum(rows[i+1]["predicted"] in ABSTAIN for i in indexes)
        wrong = len(indexes) - missed - sum(after)
        print(f"| {route} | {sum(first)}/38 | {sum(after)}/38 | {both}/38 | {wrong} | {missed} "
              f"| {sum(after[:16])}/16 | {sum(after[16:28])}/12 | {sum(after[28:34])}/6 | {sum(after[34:])}/4 |")


def sensitivity(samples):
    earlier = EVAL + [HERE.parent / path for path in ("Q2/Independent.tsv", "Q3/Novel.tsv", "Q3/Public.tsv")]
    prior = set().union(*(utterances(p.read_text(encoding="utf-8").splitlines()) for p in earlier))
    turns = (HERE / "Recovery.tsv").read_text(encoding="utf-8").splitlines()
    keep = [normalize(r.split("\t")[1]) not in prior for r in turns]
    assert len(earlier) == 10 and len(keep) == 200 and sum(keep) == 197
    print("\n## Recovery without repeated wording\n")
    print("Omit three turns matching a previous test after normalization. Retain them in chat history. "
          "Other Recovery scores use the full fixture.\n")
    print("| Route | Exact turns | Correct answers | Precision | Recall |")
    print("| --- | ---: | ---: | ---: | ---: |")
    for route in ROUTES:
        rows = [r for r, ok in zip(samples["Recovery", route], keep, strict=True) if ok]
        exact = sum(int(r["exact"]) for r in rows)
        supported = [r for r in rows if r["expected"] != "clarify"]
        good = sum(int(r["exact"]) for r in supported)
        given = sum(r["predicted"] not in ABSTAIN for r in rows)
        print(f"| {route} | {exact}/{len(rows)} ({pct(exact, len(rows))}) | {good}/{len(supported)} "
              f"| {pct(good, given)} | {pct(good, len(supported))} |")


def paired(samples):
    print("\n## Q4 on the same conversations\n")
    print("Gains and losses count exact turns relative to each named reference. Changes are in percentage "
          "points. The intervals use 10,000 paired bootstrap draws of whole chats within each set.\n")
    print("| Dataset | Reference | Gained | Lost | Exact-turn change | Paired 95% interval |")
    print("| --- | --- | ---: | ---: | ---: | ---: |")
    for name in DATASETS:
        for route in (("joint", "forget") if name in ("Recovery", "Novel") else ("joint",)):
            current, prior = samples[name, "recover"], samples[name, route]
            diff = Counter(int(a["exact"]) - int(b["exact"]) for a, b in zip(current, prior, strict=True))
            change = 100 * (diff[1] - diff[-1]) / len(current)
            print(f"| {name} | {route} | {diff[1]} | {diff[-1]} | {change:+.1f} pp | {paired_bounds(current, prior)} |")


def scope_audit(counts):
    print("\n## Q4 answerable requests by candidate availability\n")
    print("An absent selection could not be chosen given that route's prior predictions. An earlier error "
          "may change this set. Declines and misrankings here count only cases where the correct selection was available.\n")
    print("| Dataset | Route | Answerable | Correct | Absent | Absent after earlier error | Declined | Misranked |")
    print("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: |")
    rows = list(read("q4/coverage.tsv"))
    assert [(x["corpus"], x["route"]) for x in rows] == [(d, v) for v in ("forget", "recover") for d in DATASETS]
    for row in rows:
        name, route = row.pop("corpus"), row.pop("route")
        n = {key: int(value) for key, value in row.items()}
        s = counts[name, route]
        assert n["absentBeforeError"] + n["absentAfterError"] == n["absent"]
        assert n["answerable"] == s["answerables"] == sum(n[k] for k in ("correct", "absent", "declined", "misranked"))
        assert n["correct"] == s["correctlyAnswered"]
        assert n["unsupportedAnswered"] == s["expectedClarifications"] - s["correctClarifications"]
        print(f"| {name} | {route} | {n['answerable']} | {n['correct']} | {n['absent']} | "
              f"{n['absentAfterError']} | {n['declined']} | {n['misranked']} |")


def human_diagnostic():
    print("\n## Separate human banking dialogue diagnostic\n")
    print("These 50 pairs from [MultiDoGO](Human.md) contain 100 unsupported requests. "
          "Each approach runs in memory with its own previous decisions. The app column uses its parser only. "
          "The source agent responses are omitted. Precision and recall on answerable requests are undefined.\n")
    print("| Route | Clarifications | Unrouted | Inappropriate answers | Inappropriate follow-ups | Both clarified |")
    print("| --- | ---: | ---: | ---: | ---: | ---: |")
    rows = list(read("q4/human-results.tsv"))
    assert [r["route"] for r in rows] == list(ROUTES)
    for row in rows:
        route = row.pop("route")
        n = {key: int(value) for key, value in row.items()}
        assert n["turns"] == 100 == n["clarified"] + n["unrouted"] + n["wrongAnswers"]
        assert n["wrongFollowups"] <= min(n["wrongAnswers"], 50)
        assert n["bothClarified"] <= min(50, n["clarified"] // 2)
        print(f"| {route} | {n['clarified']}/100 | {n['unrouted']} | {n['wrongAnswers']} | "
              f"{n['wrongFollowups']}/50 | {n['bothClarified']}/50 |")


def main():
    samples, counts, errors = validated()
    print("# Q4 conversational recovery evaluation\n")
    print("The routes are the app (current), Q1 alone (learned), Q1 hybrid (hybrid), Q2 (verified), "
          "Q3 (joint), the Q3 scorer alone (raw) or with unsupported checks (guardedRaw), "
          "and Q4 without (forget) or with (recover) pending memory. Each builds its own history.\n")
    print("Exact turns include correct clarifications. Precision divides correct answers by all answers given. "
          "Recall divides them by answerable requests. Missed counts supported requests deferred. "
          "Follow-ups count exact turns after each opening. Pooled rates weight each turn equally. "
          "The separate human dialogue study is excluded.")
    results("New synthetic recovery chats", ["Recovery"], counts)
    repairs(samples)
    sensitivity(samples)
    results("Public human-written single-turn questions", ["Public"], counts)
    results("Earlier synthetic sets", [n for n in PREVIOUS if n != "Public"], counts)
    results("Totals across fixtures", GROUPS, counts)
    paired(samples)
    scope_audit(counts)
    human_diagnostic()
    print("\n## Wrong answers by cause\n")
    print("Each wrong answer appears once. Unsupported requests take precedence, followed by wrong "
          "operations and incorrect item or date selection.\n")
    print("| Dataset | Route | Unsupported | Wrong operation | Items only | Dates only | Items and dates |")
    print("| --- | --- | ---: | ---: | ---: | ---: | ---: |")
    for name in ("Recovery", "Novel", "Public", *GROUPS):
        for route in ROUTES:
            e = errors[name, route]
            print(f"| {name} | {route} | {e['unsupported']} | {e['operation']} "
                  f"| {e['items']} | {e['dates']} | {e['both']} |")


if __name__ == "__main__":
    main()
