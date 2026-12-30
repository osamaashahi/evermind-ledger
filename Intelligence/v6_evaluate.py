"""Replay frozen V6 and earlier classifiers. No model or threshold selection."""
import argparse
import csv
import json
from pathlib import Path

from independent_evaluate import MODEL_HASH, unique_rows, validate
from model import decision
from train import RESULTS, packed, publish, results, top
from v4_evaluate import paired, share
import v5_evaluate as prior
from v5_base import CONTROL, predict
from v6_data import V6, audit, read
from v6_fit import LEXICAL
from v6_model import MODEL, NB, RECIPE
from v6_train import ARMS, TARGET, classify, infer, metrics

SCORES = RESULTS / "v6_scores.jsonl"
REPORT = RESULTS / "v6_evaluation.json"
RATINGS = V6 / "reviews.csv"
OLDER = ("regression", "blind", "followup", "unseen")
TASKS = ("event", "ready")


def datasets():
    sections, _ = prior.datasets()
    old = unique_rows(sections)
    a, b = prior.independent(old, {}, None, True)
    if prior.digest(prior.SNAPSHOT) != json.loads(prior.REPORT.read_bytes())["scoresSha256"]:
        raise ValueError("V5 snapshot changed")
    sections["aggregate"]["priorV6"] = sum(sections["groups"].values(), [])
    sections["groups"]["blind6"] = read("blind")
    sections["development"]["layeredDev"] = read("dev")
    return sections, a, b


def replay(rows, a, b, source, check):
    # The V5 score file covers all 4,979 prior cases. Only save new scores.
    if source:
        original = source / "model_weights.json"
        if prior.digest(original) != MODEL_HASH:
            raise ValueError("Original weights changed")
        new = [r for r in rows if r.id not in a]
        extra = dict(zip((r.id for r in new), zip(predict(source, original, new),
                                                   predict(source, CONTROL, new), strict=True), strict=True))
        fresh = predict(source, NB, rows)
        lines = [packed([r.id, v, *extra.get(r.id, ())]) for r, v in zip(rows, fresh, strict=True)]
    else:
        lines = SCORES.read_text(encoding="utf-8").splitlines()
    multi = {}
    for row, line in zip(rows, lines, strict=True):
        key, vector, *pair = json.loads(line)
        if key != row.id or key in multi or len(pair) != (0 if key in a else 2):
            raise ValueError(f"Changed replay input at {key}")
        for v in (vector, *pair):
            validate(row, v)
        multi[key] = vector
        if pair:
            a[key], b[key] = pair
    if source:
        publish(SCORES, "\n".join(lines) + "\n", check)
    return multi


def score(rows, a, b, multi, recipe):
    vectors, thresholds, _ = prior.score(rows, a, b)
    for key in ("bestSimple", "removeExpert"):
        vectors.pop(key)
        thresholds.pop(key)
    components = infer(rows, vectors["v4b"], b, multi)
    vectors["v6"] = {}
    thresholds["v6"] = recipe["intent"]["cutoff"]
    layers = {}
    for row in rows:
        v, layer = classify(components[row.id], recipe)
        validate(row, v)
        if layer["ready"] and not layer["event"]:
            raise ValueError("Eligibility without event")
        vectors["v6"][row.id] = v
        layers[row.id] = layer
    return vectors, thresholds, layers, components


def goals(stats):
    fields = ("precision", "recall", "routingAccuracy", "accuracy")
    return {k: stats[k] >= TARGET for k in fields if stats.get(k) is not None}


def layer_metrics(rows, truth, layers, recipe):
    output = {}
    for key in TASKS:
        positives = sum(truth[r.id][key] for r in rows)
        tp = sum(truth[r.id][key] and layers[r.id][key] for r in rows)
        fp = sum(not truth[r.id][key] and layers[r.id][key] for r in rows)
        stats = metrics(tp, fp, positives, len(rows))
        stats.update(cutoff=recipe[key]["cutoff"], total=len(rows), atLeast98=goals(stats),
                     precisionWilson95=prior.wilson(tp, tp+fp), recallWilson95=prior.wilson(tp, positives))
        output[key] = stats
    output["bothCorrect"] = sum(all(truth[r.id][k] == layers[r.id][k] for k in TASKS) for r in rows)
    output["missedReadyAtEvent"] = sum(truth[r.id]["ready"] and not layers[r.id]["event"] for r in rows)
    return output


def reviews(groups, layers, recipe):
    with RATINGS.open(encoding="utf-8", newline="") as f:
        data = list(csv.DictReader(f))
    rows = sum((groups[k] for k in OLDER), [])
    if len(data) != len(rows) or {r.id for r in rows} != {a["id"] for a in data}:
        raise ValueError("Changed review membership")
    ratings = [{a["id"]: {task: int(a[task + i]) for task in TASKS} for a in data} for i in ("1", "2")]
    for table in ratings:
        if not all(0 <= d["ready"] <= d["event"] <= 1 for d in table.values()):
            raise ValueError("Invalid rating")
    output = {}
    for name, selected in [(k, groups[k]) for k in OLDER] + [("all", rows)]:
        agreed = {k: sum(ratings[0][r.id][k] == ratings[1][r.id][k] for r in selected) for k in TASKS}
        output[name] = dict(total=len(selected), agreed=agreed,
                            raters=[layer_metrics(selected, t, layers, recipe) for t in ratings])
    return output


def compare(sections, vectors, thresholds, layers, components, recipe):
    previous = json.loads(prior.REPORT.read_bytes())
    result = {k: v for k, v in previous.items() if k.endswith("Sha256") or k == "labels"}
    result.update(v6Hashes={p.name: prior.digest(p) for p in (MODEL, RECIPE, LEXICAL, NB)},
                  v6ScoresSha256=prior.digest(SCORES), reviewSha256=prior.digest(RATINGS),
                  layers={}, paired={}, targets={}, components={})
    for section, groups in sections.items():
        result[section], result["paired"][section] = {}, {}
        for name, rows in groups.items():
            binary = name in {"regression", "oldFixed", "priorAll", "priorV6"} or len({r.label for r in rows}) == 1
            table, preds = {}, {}
            for arm, values in vectors.items():
                stats, pred = prior.summarize(rows, values, thresholds[arm], binary)
                if arm != "v6" and name in previous[section] and stats != previous[section][name][arm]:
                    raise ValueError(f"Changed V5 benchmark {name}/{arm}")
                table[arm], preds[arm] = stats, pred
            result[section][name] = table
            result["paired"][section][name] = {k: paired(p, preds["v6"]) for k, p in preds.items() if k != "v6"}
            if name in ("blind6", "layeredDev"):
                truth = {r.id: {k: getattr(r, k) for k in TASKS} for r in rows}
                result["layers"][name] = layer_metrics(rows, truth, layers, recipe)
            if section == "aggregate" or name in ("blind6", "layeredDev"):
                result["targets"][name] = goals(table["v6"])
                # Isolate the individual components, keeping the same operating point.
                result["components"][name] = {
                    arm: prior.summarize(rows, {r.id: components[r.id].scores[i] for r in rows},
                                         thresholds["v6"], binary)[0] for i, arm in enumerate(ARMS)}
    result["earlierReviews"] = reviews(sections["groups"], layers, recipe)
    return result


def decisions(path, groups, vectors, thresholds, layers):
    with path.open("x", encoding="utf-8", newline="") as f:
        writer = csv.writer(f, lineterminator="\n")
        writer.writerow(["group", "id", "expected"] + [f"{arm}_{k}" for arm in vectors for k in
                         ("top", "decision", "purchase_score")] + ["event_expected", "ready_expected",
                         "event", "ready", "event_score", "ready_score"])
        for group, rows in groups.items():
            for r in rows:
                out = [group, r.id, r.label]
                for arm, values in vectors.items():
                    v = values[r.id]
                    out.extend([top(v), decision(v, thresholds[arm]), round(v[0], 12)])
                layer = layers[r.id]
                writer.writerow(out + [getattr(r, "event", ""), getattr(r, "ready", ""),
                                       int(layer["event"]), int(layer["ready"]),
                                       round(layer["eventScore"], 12), round(layer["readyScore"], 12)])


def recognition(path, report):
    fields = ("total", "cutoff", "captured", "false", "missed", "held", "precision", "recall", "routingAccuracy")
    with path.open("x", encoding="utf-8", newline="") as stream:
        writer = csv.writer(stream, lineterminator="\n")
        writer.writerow(["dataset", "labels", "task", *fields])
        groups = [(name, "writer", group) for name, group in report["layers"].items()]
        for key, earlier in report["earlierReviews"].items():
            groups.extend((key, "reviewer" + str(i), group) for i, group in enumerate(earlier["raters"], 1))
        for key, source, group in groups:
            for task in TASKS:
                writer.writerow([key, source, task, *(group[task][k] for k in fields)])


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, help="use the reviewed predictors to generate or check the snapshot")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--summary", type=Path)
    parser.add_argument("--review", type=Path)
    parser.add_argument("--recognition", type=Path)
    args = parser.parse_args()
    audit()
    sections, a, b = datasets()
    rows = unique_rows(sections)
    multi = replay(rows, a, b, args.source, args.check)
    recipe = json.loads(RECIPE.read_bytes())
    vectors, thresholds, layers, components = score(rows, a, b, multi, recipe)
    report = compare(sections, vectors, thresholds, layers, components, recipe)
    publish(REPORT, results(report), args.check)
    if args.summary:
        prior.summary_csv(args.summary, report, sections, vectors)
    if args.recognition:
        recognition(args.recognition, report)
    if args.review:
        decisions(args.review, sections["groups"], vectors, thresholds, layers)
    print("Captured/false", *vectors)
    for section in sections:
        for name, runs in report[section].items():
            print(name, *(f"{r['captured']}/{r['false']}" for r in runs.values()))
    print(report["layers"]["blind6"])


if __name__ == "__main__":
    main()
