"""Check all frozen SQLite routes against Q4 and print the Q5 evaluation."""

from collections import Counter, defaultdict
from pathlib import Path
import random
import sys

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE.parent))
from prepare import OUT
from Q3.compare import error_counts, fraction
from Q4.compare import ABSTAIN, DATASETS as PREVIOUS, ROUTES as BASELINES, pct
from report import check, read

DATASETS = {**PREVIOUS, "Challenge": 200}
ROUTES = (*BASELINES, "correct")
GROUPS = {"Previous eleven": tuple(PREVIOUS), "All twelve": tuple(DATASETS)}


def verify_baselines():
    """Require byte-identical old rows, including ordering and line endings."""
    for file in ("results.tsv", "human-results.tsv"):
        lines = (OUT / "q5" / file).read_bytes().splitlines(keepends=True)
        prior = [line for line in lines if not line.startswith((b"Challenge\t", b"correct\t"))
                 and b"\tcorrect\t" not in line]
        if b"".join(prior) != (HERE.parent / "Q4" / file).read_bytes():
            raise ValueError(f"Q5 replay differs from Q4/{file}")


def verify_rows(rows, baseline, totals):
    check(rows, baseline, totals)
    supported = [r for r in rows if r["expected"] != "clarify"]
    active = [r for r in supported if r["predicted"] not in ABSTAIN]
    follow = [r for r in rows if r["position"] != "0"]
    assert len(supported) == totals["answerables"]
    assert len(rows) - len(supported) == totals["expectedClarifications"]
    assert len(supported) - len(active) == totals["missedAnswers"]
    assert sum(r["predicted"] == "none" for r in rows) == totals["nonAnswers"]
    assert sum(r["predicted"] == "clarify" for r in rows) == totals["clarifications"]
    assert sum(r["expected"] == r["predicted"] == "clarify" for r in rows) == totals["correctClarifications"]
    assert sum(r["expected"] == r["predicted"] for r in active) == totals["answerableOperationExact"]
    assert sum(int(r["items"]) for r in active) == totals["itemsExact"]
    assert sum(int(r["dates"]) for r in active) == totals["periodExact"]
    assert len(follow) == totals["followups"]
    assert len(rows) - len(follow) == totals["initialTurns"] == totals["dialogues"]
    assert sum(int(r["exact"]) for r in follow) == totals["followupExact"]
    for i, r in enumerate(rows):
        d, t = int(r["dialogue"]), int(r["position"])
        if t == 0:
            assert d == (int(rows[i - 1]["dialogue"]) + 1 if i else 0)
        else:
            assert i and d == int(rows[i - 1]["dialogue"]) and t == int(rows[i - 1]["position"]) + 1
        for flag, field in (("missingItem", "items"), ("missingDate", "dates")):
            assert r[flag] in ("0", "1")
            if r[flag] == "1":
                assert r["expected"] != "clarify" and r["predicted"] not in ABSTAIN and r[field] == "0"


def validated():
    if not __debug__:
        raise RuntimeError("Run comparison with Python assertions enabled")
    verify_baselines()
    samples = defaultdict(list)
    for row in read("q5/results.tsv.turns"):
        samples[row["corpus"], row["variant"]].append(row)
    scores = list(read("q5/results.tsv"))
    keys = [(c, m) for c in DATASETS for m in ROUTES]
    if list(samples) != keys or [(r["corpus"], r["variant"]) for r in scores] != keys:
        raise ValueError("Incomplete or misordered Q5 replay")
    counts, errors = defaultdict(Counter), defaultdict(Counter)
    for score in scores:
        name, route = score.pop("corpus"), score.pop("variant")
        s = Counter({k: int(v) for k, v in score.items()})
        rows = samples[name, route]
        assert len(rows) == DATASETS[name]
        verify_rows(rows, samples[name, "current"], s)
        wrong = error_counts(rows)
        assert wrong.total() == s["wrongAnswers"]
        for field in ("missingItem", "missingDate"):
            wrong[field] = sum(int(r[field]) for r in rows)
        counts[name, route], errors[name, route] = s, wrong
        for group, members in GROUPS.items():
            if name in members:
                counts[group, route].update(s)
                errors[group, route].update(wrong)
    return samples, counts, errors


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


def paired_change(samples, names):
    """Stratify by dataset. Local dialogue numbers repeat between datasets."""
    diff = Counter()
    strata = []
    for name in names:
        chats = defaultdict(list)
        for a, b in zip(samples[name, "correct"], samples[name, "recover"], strict=True):
            delta = int(a["exact"]) - int(b["exact"])
            chats[a["dialogue"]].append(delta)
            diff[delta] += 1
        strata.append([(sum(chat), len(chat)) for chat in chats.values()])
    rng = random.Random(902)
    estimates = []
    for _ in range(10000):
        gain = size = 0
        for chats in strata:
            values, lengths = zip(*rng.choices(chats, k=len(chats)))
            gain += sum(values)
            size += sum(lengths)
        estimates.append(100 * gain / size)
    estimates.sort()
    delta = 100 * (diff[1] - diff[-1]) / diff.total()
    return diff[1], diff[-1], delta, estimates[249], estimates[9749]


def paired(samples):
    print("\n## Paired changes from Q4 to Q5\n")
    print("Gains and losses are turns that change exactness. Intervals use 10,000 bootstrap "
          "draws of whole chats within each dataset, preserving paired predictions. "
          "The pooled change weights every turn equally.\n")
    print("| Dataset | Gained | Lost | Exact-turn change | Paired 95% interval |")
    print("| --- | ---: | ---: | ---: | ---: |")
    for name in (*GROUPS, *DATASETS):
        plus, minus, change, low, high = paired_change(samples, GROUPS.get(name, (name,)))
        print(f"| {name} | {plus} | {minus} | {change:+.2f} pp | {low:+.2f} to {high:+.2f} pp |")


def repairs(samples):
    print("\n## First answerable turn after a required clarification\n")
    print("Recovery uses the 38 designated pairs in [the protocol](../Q4/Recovery.md). "
          "For Challenge, every clarification followed immediately by an answerable turn "
          "in the same chat qualifies, including fresh requests. Selection uses reference labels "
          "only. Both correct requires an explicit clarification and an exact next answer.\n")
    print("| Dataset | Route | Clarified first | Exact next answer | Both correct | Wrong answer | Deferred |")
    print("| --- | --- | ---: | ---: | ---: | ---: | ---: |")
    for name in ("Recovery", "Challenge"):
        base = samples[name, "current"]
        pairs = [i for i in range(1, len(base)) if base[i]["position"] != "0"
                 and base[i-1]["expected"] == "clarify" and base[i]["expected"] != "clarify"
                 and (name != "Recovery" or int(base[i]["dialogue"]) < 38)]
        if name == "Recovery":
            assert [int(base[i]["dialogue"]) for i in pairs] == list(range(38))
        for route in ROUTES:
            rows = samples[name, route]
            first = sum(int(rows[i-1]["exact"]) for i in pairs)
            after = sum(int(rows[i]["exact"]) for i in pairs)
            both = sum(rows[i-1]["exact"] == rows[i]["exact"] == "1" for i in pairs)
            missed = sum(rows[i]["predicted"] in ABSTAIN for i in pairs)
            n = len(pairs)
            print(f"| {name} | {route} | {fraction(first, n)} | {fraction(after, n)} | "
                  f"{fraction(both, n)} | {n - missed - after} | {missed} |")


def scope_audit(errors):
    print("\n## Wrong answers and dropped restrictions\n")
    print("The first five counts partition wrong answers. The last two overlap those counts "
          "and each other. A dropped restriction means a requested named selection became "
          "unfiltered, a bounded date became all dates, or the corresponding comparison side "
          "was omitted. Only answers to supported requests qualify.\n")
    print("| Dataset | Route | Unsupported | Wrong operation | Items only | Dates only | Both | "
          "Dropped item filter | Dropped date filter |")
    print("| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    for name in (*GROUPS, *DATASETS):
        for route in ("recover", "correct"):
            e = errors[name, route]
            print(f"| {name} | {route} | {e['unsupported']} | {e['operation']} | {e['items']} | "
                  f"{e['dates']} | {e['both']} | {e['missingItem']} | {e['missingDate']} |")


def challenge_breakdown(samples):
    print("\n## Predefined challenge groups\n")
    print("Opening repairs measure the first two turns of the 25 designated repair chats. "
          "The ten missing-item chats include follow-ups and other questions. "
          "The last fifteen mix comparison, scope changes and ambiguity.\n")
    print("| Route | Both opening turns exact | Missing-item chats, exact turns | Mixed chats, exact turns |")
    print("| --- | ---: | ---: | ---: |")
    for route in ROUTES:
        rows = samples["Challenge", route]
        assert len(rows) == 200
        assert all(int(r["dialogue"]) == i // 4 and int(r["position"]) == i % 4 for i, r in enumerate(rows))
        assert all(rows[i]["expected"] == "clarify" and rows[i+1]["expected"] != "clarify"
                   for i in range(0, 100, 4))
        pairs = sum(rows[i]["exact"] == rows[i+1]["exact"] == "1" for i in range(0, 100, 4))
        missing = sum(int(r["exact"]) for r in rows[100:140])
        mixed = sum(int(r["exact"]) for r in rows[140:])
        print(f"| {route} | {pairs}/25 | {missing}/40 | {mixed}/60 |")


def gates(counts, errors):
    print("\n## Eligibility for the pilot\n")
    print("Each dataset must independently meet the 98% floor on all three metrics. "
          "Any unsupported answer or detected loss of a filter blocks release. "
          "Independent human expense conversations and device validation are still required.\n")
    print("| Route | Exact ≥98% | Precision ≥98% | Recall ≥98% | All three | All three and no detected safety errors |")
    print("| --- | ---: | ---: | ---: | ---: | ---: |")
    for route in ROUTES:
        passes = Counter()
        for name in DATASETS:
            c, e = counts[name, route], errors[name, route]
            good = c["correctlyAnswered"]
            criteria = [(c["exact"], c["turns"]), (good, good + c["wrongAnswers"]), (good, c["answerables"])]
            passed = [d > 0 and 100 * n >= 98 * d for n, d in criteria]
            for k, yes in enumerate(passed):
                passes[k] += yes
            passes[3] += all(passed)
            passes[4] += all(passed) and not (e["unsupported"] or e["missingItem"] or e["missingDate"])
        print(f"| {route} | " + " | ".join(f"{passes[k]}/{len(DATASETS)}" for k in range(5)) + " |")


def human_diagnostic():
    print("\n## Separate human banking dialogue diagnostic\n")
    print("The 50 [MultiDoGO](../Q4/Human.md) dialogues contain only unsupported requests. "
          "Each route runs in memory with its own history. Current uses the app parser. "
          "Answer precision and recall have no positive examples to evaluate here.\n")
    print("| Route | Clarifications | Unrouted | Inappropriate answers | Inappropriate follow-ups | Both clarified |")
    print("| --- | ---: | ---: | ---: | ---: | ---: |")
    rows = list(read("q5/human-results.tsv"))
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
    print("# Q5 conversational query evaluation\n")
    print("The routes are the app (current), Q1 alone (learned), Q1 hybrid (hybrid), Q2 (verified), "
          "Q3 (joint), the Q3 scorer alone (raw) or guarded (guardedRaw), Q4 without (forget) "
          "or with (recover) pending memory, and Q5 (correct). Each builds its own history. "
          "All 99 previous benchmark rows and nine human diagnostic rows reproduce Q4 byte for byte.\n")
    print("Exact turns include correct clarifications. Precision divides correct answers by all answers "
          "given. Recall divides them by answerable requests. Missed counts deferred answerable requests. "
          "Follow-ups exclude each opening. Pooled results exclude the separate human banking diagnostic.")
    results("Pooled results", GROUPS, counts)
    results("New synthetic conversations", ["Challenge"], counts)
    gates(counts, errors)
    challenge_breakdown(samples)
    paired(samples)
    repairs(samples)
    results("Earlier public human-written questions", ["Public"], counts)
    results("Earlier synthetic sets", [n for n in PREVIOUS if n != "Public"], counts)
    scope_audit(errors)
    human_diagnostic()


if __name__ == "__main__":
    main()
