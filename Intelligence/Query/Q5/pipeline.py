"""Run bounded, development-only correction experiments. Never score a benchmark here."""

import argparse
from collections import Counter
from concurrent.futures import ProcessPoolExecutor
from hashlib import sha256
import json
from pathlib import Path
import shutil
import subprocess
from tempfile import TemporaryDirectory

from data import Data, FAMILIES, HERE, OUT
from learn import fit, configs

RUNNER = OUT / "q1"
SPLITS = ("feedback", "selection", "regression")
RANKING = SPLITS[1:]
TARGET = 0.98
OUTCOMES = ("correct", "refused", "missed", "unsupported", "operation", "items", "dates")


def ratio(n, d):
    return n / d if d else 0.0


def summarize(c):
    n = sum(c[k] for k in OUTCOMES)
    exact = c["correct"] + c["refused"]
    wrong = n - exact - c["missed"]
    return dict(turns=n, exact=exact, wrong=wrong, missed=c["missed"], unsupported=c["unsupported"],
                dropped=c["dropped"], accuracy=ratio(exact, n),
                precision=ratio(c["correct"], c["correct"] + wrong),
                recall=ratio(c["correct"], n - c["refused"] - c["unsupported"]))


def priority(c):
    # Accuracy already counts every error once. Add a second unit for
    # answering incorrectly and a third for a lost filter or unsupported query.
    return c["turns"] - c["exact"] + c["wrong"] + c["dropped"] + c["unsupported"]


def rank(result):
    scores = [result["scores"][key] for key in RANKING]
    return (sum(priority(c) / c["turns"] for c in scores),
            sum(c["wrong"] for c in scores), -sum(c["exact"] for c in scores))


def reached(scores):
    return all(not c["dropped"] and not c["unsupported"] and
               min(c["accuracy"], c["precision"], c["recall"]) >= TARGET for c in scores.values())


def allocate(patterns, budget):
    """Divvy up a fixed dialogue budget, retaining one sample per family."""
    if budget < len(FAMILIES):
        raise ValueError("Insufficient dialogue budget")
    needs = {f: 1 + priority(summarize(Counter(patterns[f]))) for f in FAMILIES}
    total = sum(needs.values())
    extra = budget - len(FAMILIES)
    counts = {f: 1 + needs[f] * extra // total for f in FAMILIES}
    for f in sorted(needs, key=lambda k: -(needs[k] * extra % total))[:budget - sum(counts.values())]:
        counts[f] += 1
    return counts


def evaluate(directory, name, model):
    sources = [directory / f"{s}.tsv" for s in SPLITS]
    raw = subprocess.check_output([RUNNER, "q5-score", model, *sources], text=True)
    (directory / f"{name}.tsv").write_text(raw, encoding="utf-8")
    splits = {s: Counter() for s in SPLITS}
    errors = {f: Counter() for f in FAMILIES}
    # Verify the Swift output has exactly the expected dialogue boundaries.
    expected = []
    for split, path in zip(SPLITS, sources):
        count = Counter()
        for row in path.read_text(encoding="utf-8").splitlines():
            group = row.split("\t", 1)[0]
            expected.append((split, group, str(count[group])))
            count[group] += 1
    for line, key in zip(raw.splitlines(), expected, strict=True):
        split, group, position, outcome, item, date = line.split("\t")
        if (split, group, position) != key or outcome not in OUTCOMES or {item, date} - {"0", "1"}:
            raise ValueError("Malformed development score")
        counter = Counter([outcome])
        if "1" in (item, date):
            counter["dropped"] += 1
        splits[split].update(counter)
        if split == "feedback":
            errors[group[:-2]].update(counter)
    return dict(name=name, scores={k: summarize(c) for k, c in splits.items()}, feedback=errors)


def train(directory, index, config, features):
    name = f"r{index}-{config['name']}"
    path = directory / f"{name}.json"
    stats = fit(features, config, path)
    return dict(evaluate(directory, name, path), config=config, fit=stats, sha256=digest(path))


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def export(path):
    out = path.with_suffix(".jsonl")
    subprocess.run([RUNNER, "q5-export", path, out], check=True)
    return out


def report(run):
    rows = ["# Q5 development leaderboard", "",
            "Selection and regression have equal weight. Rank minimizes the sum of their error rates, "
            "counting each wrong answer twice and adding one penalty for each dropped scope and unsupported answer. "
            "Ties favor fewer wrong answers, more correct turns, then earlier fits. "
            "Feedback steers augmentation only. These are development results.", "",
            "| Rank | Candidate | Training turns | Feedback exact | Selection exact | Selection precision | Selection recall | "
            "Regression exact | Regression precision | Regression recall | Wrong¹ | Scope losses¹ | Cost |",
            "| ---: | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"]
    for i, r in enumerate(run["ranked"], 1):
        f, a, b = (r["scores"][s] for s in SPLITS)
        rows.append(f"| {i} | {r['name']} | {r.get('fit', {}).get('turns', '–')} | {f['exact']}/{f['turns']} "
                    f"| {a['exact']}/{a['turns']} | {a['precision']:.2%} | {a['recall']:.2%} "
                    f"| {b['exact']}/{b['turns']} | {b['precision']:.2%} | {b['recall']:.2%} "
                    f"| {a['wrong']+b['wrong']} | {a['dropped']+b['dropped']} | {rank(r)[0]:.5f} |")
    rows += ["", "¹ Selection and regression combined. The control is frozen Q4. The guard uses Q5 proposals "
             "without a trained reranker.", "", f"Selected fit **{run['selected']}**. "
             f"Best route including controls **{run['ranked'][0]['name']}**. Stop reason **{run['stop']}**.", "",
             "## Failure-driven allocation", "",
             "Each round adds whole generated conversations to the previous training pool. "
             "The first pass uses the seed pool alone. Later allocations use only feedback errors "
             "from the best fit so far. The manifest records rejected overlaps, search settings, "
             "training coverage, all errors and hashes.", "",
             "| New round | Source | Failure family | Missed | Unsupported | Operation | Items | Dates | Dropped | New chats |",
             "| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |"]
    lookup = {r["name"]: r for r in run["ranked"]}
    for allocation in run["data"]["rounds"]:
        source = allocation["source"]
        for family in FAMILIES:
            errors = Counter(lookup[source]["feedback"][family])
            values = " | ".join(str(errors[k]) for k in OUTCOMES[2:] + ("dropped",))
            rows.append(f"| {allocation['index']} | {source} | {family} | {values} | {allocation['counts'][family]} |")
    return "\n".join(rows) + "\n"


def run(args, directory):
    data = Data(directory)
    if any(any(v.values()) for v in data.manifest["overlaps"].values()):
        raise ValueError("Resolve overlap before using the Q5 splits")
    features = []
    results = []
    best, stagnant, stop = None, 0, "budget"
    with ProcessPoolExecutor(max_workers=args.workers) as pool:
        baselines = [pool.submit(evaluate, directory, name, name) for name in ("control", "guard")]
        features.append(export(directory / "seed.tsv"))
        results.extend(task.result() for task in baselines)
        for index in range(args.rounds):
            if best is not None:
                counts = allocate(best["feedback"], args.budget)
                source = data.augment(index, counts, args.seed)
                data.manifest["rounds"][-1]["source"] = best["name"]
                features.append(export(source))
            settings = configs(index, best and best["config"], args.seed)
            tasks = [pool.submit(train, directory, index, c, features) for c in settings]
            batch = [task.result() for task in tasks]
            results.extend(batch)
            winner = min(batch, key=rank)
            if best is None or rank(winner) < rank(best):
                best, stagnant = winner, 0
            else:
                stagnant += 1
            print(f"Round {index} winner {winner['name']}, best fit {best['name']}, cost {rank(best)[0]:.5f}", flush=True)
            if reached(best["scores"]):
                stop = "development target"
                break
            if stagnant >= args.patience:
                stop = "plateau"
                break
    manifest = dict(selected=best["name"], stop=stop, ranked=sorted(results, key=rank),
                    data=data.manifest, advisor=digest(HERE.parent / "Q4/weights.json"),
                    settings={k: v for k, v in vars(args).items() if k != "workers"})
    path = directory / f"{best['name']}.json"
    if digest(path) != best["sha256"]:
        raise ValueError("Selected fit changed during training")
    shutil.copyfile(path, directory / "weights.json")
    (directory / "training.json").write_text(json.dumps(manifest, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    (directory / "ranking.md").write_text(report(manifest), encoding="utf-8")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--rounds", type=int, default=4)
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--budget", type=int, default=512, help="New chats per additional round")
    parser.add_argument("--patience", type=int, default=2)
    parser.add_argument("--seed", type=int, default=6187)
    args = parser.parse_args()
    if min(args.rounds, args.patience, args.workers) < 1 or args.budget < len(FAMILIES):
        parser.error("Expected positive rounds, patience, workers and at least eight chats")
    target = OUT / "q5"
    target.mkdir(exist_ok=True)
    with TemporaryDirectory(dir=target) as temp:
        path = Path(temp)
        run(args, path)
        for file in ("weights.json", "ranking.md", "training.json"):
            (path / file).replace(target / file)
    print((target / "ranking.md").read_text(encoding="utf-8"))


if __name__ == "__main__":
    main()
