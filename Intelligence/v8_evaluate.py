"""Paired comparisons of frozen models. Test messages never affect fitting or selection."""
import argparse
import csv
from dataclasses import replace
import json
from pathlib import Path

from independent_evaluate import MODEL_HASH, unique_rows, validate
from model import decision
from train import RESULTS, packed, publish, results, top
from v4_evaluate import paired
import v5_base
import v5_evaluate as prior
import v6_evaluate as six
import v6_model
import v7_data
import v7_evaluate as seven
import v7_metrics as scores
import v7_model
import v7_original
import v8_data as data
import v8_model as model
import v8_rank
import v8_verify
from V8.verify_archive import verify

SCORES = RESULTS / "v8_scores.jsonl"
REPORT = RESULTS / "v8_evaluation.json"
LAYERED = (*seven.LAYERED, "blind8", "archive", "dev8")
NATIVE = ("v7", "v8")


def datasets(source, check):
    sections, a, b, multi = seven.datasets(None, True)
    groups = sections["groups"]
    sections["aggregate"]["priorV8"] = sum(groups.values(), [])
    groups["blind8"] = data.load("blind")
    groups["archive"] = data.load("archive")
    sections["development"]["dev8"] = data.load("dev")
    rows = groups["blind8"] + groups["archive"] + sections["development"]["dev8"]
    if source:
        original = source / "model_weights.json"
        if prior.digest(original) != MODEL_HASH:
            raise ValueError("Changed original independent weights")
        arrays = [v5_base.predict(source, p, rows) for p in (original, v5_base.CONTROL, v6_model.NB)]
        lines = [packed([r.id, *vs]) for r, *vs in zip(rows, *arrays, strict=True)]
        publish(SCORES, "\n".join(lines) + "\n", check)
    for row, line in zip(rows, SCORES.read_text().splitlines(), strict=True):
        key, *channels = json.loads(line)
        if row.id != key or key in a:
            raise ValueError("Changed replay membership")
        for table, vec in zip((a, b, multi), channels, strict=True):
            validate(row, vec)
            table[key] = vec
    return sections, a, b, multi


def predict(rows, a, b, multi):
    vs, ts, layers, recipes, previous = seven.predict(rows, a, b, multi)
    xs = model.infer(rows, previous)
    recipe = recipes["v8"] = json.loads(model.RECIPE.read_bytes())
    vs["v8"], layers["v8"], ts["v8"] = {}, {}, recipe["intent"]["cutoff"]
    chosen = {}
    for row in rows:
        x = xs[row.id]
        spans = chosen[row.id] = model.fields(x, recipe["fields"])
        vec, out = model.classify(x, recipe, spans)
        validate(row, vec)
        scores.check_output(row, out)
        vs["v8"][row.id], layers["v8"][row.id] = vec, out
    return vs, ts, layers, recipes, xs, chosen


def controlled(rows, vs, ts, xs, chosen, recipe):
    def score(row, arm):
        spans = chosen[row.id]
        route = decision(vs[arm][row.id], ts[arm]) == "purchase"
        score = model.eligibility(xs[row.id], spans, recipe["ready"])
        return scores.proposal(row, dict(ready=route and score >= recipe["ready"]["cutoff"], spans=spans))

    return {k: scores.metric(score(r, k) for r in rows) for k in vs}


def ablate(rows, xs, layers, recipes):
    recipe, earlier = recipes["v8"], recipes["v7"]["ready"]
    # All settings are held fixed. Components interact and effects need not add.
    variants = dict(independent={}, noReranking={}, noContext={}, oldEvent={}, oldReadiness={})
    for r in rows:
        x = xs[r.id]
        old = layers["v7"][r.id]
        for k, config in (("independent", dict(joint=0., context=0.)),
                          ("noReranking", dict(recipe["fields"], joint=0.)),
                          ("noContext", dict(recipe["fields"], context=0.))):
            variants[k][r.id] = model.classify(x, dict(recipe, fields=config))[1]
        spans = model.fields(x, recipe["fields"])
        score = model.eligibility(x, spans, recipe["ready"])
        variants["oldEvent"][r.id] = dict(spans=spans, ready=old["event"] and score >= recipe["ready"]["cutoff"])
        old_score = v7_model.ready_score(x.previous, layers["v8"][r.id]["event"], spans, earlier)
        variants["oldReadiness"][r.id] = dict(spans=spans, ready=old_score >= earlier["cutoff"])
    return {key: scores.metric(scores.proposal(r, out[r.id]) for r in rows) for key, out in variants.items()}


def gains(rows, before, after):
    pairs = [(scores.proposal(r, before[r.id]), scores.proposal(r, after[r.id])) for r in rows]
    result = {}
    for key, cases in (("positive", [p for p in pairs if p[0][0]]),
                       ("negative", [p for p in pairs if not p[0][0]])):
        gained = sum(y != a and y == b for (y, a), (_, b) in cases)
        lost = sum(y == a and y != b for (y, a), (_, b) in cases)
        result[key] = dict(gained=gained, lost=lost, total=len(cases))
    return result


def compare(sections, gold, vs, ts, layers, recipes, xs, chosen):
    old = json.loads(seven.REPORT.read_bytes())
    assets = (SCORES, *sorted(data.V8.glob("*.json")), *sorted(data.V8.glob("*.csv")))
    report = dict(hashes={p.name: prior.digest(p) for p in assets}, paired={}, proposalChanges={}, layers={},
                  earlierReviews={}, extraction={}, controlled={}, annotatedOnly={}, ablations={})
    for section, groups in sections.items():
        report[section], report["paired"][section] = {}, {}
        for name, rows in groups.items():
            binary = name in {"regression", "oldFixed", "priorAll", "priorV6", "priorV7", "priorV8"} or len({r.label for r in rows}) == 1
            table, preds = {}, {}
            for arm, vectors in vs.items():
                stats, pred = prior.summarize(rows, vectors, ts[arm], binary)
                if name in old[section] and arm != "v8" and stats != old[section][name][arm]:
                    raise ValueError(f"Changed intent result on {name} for {arm}")
                table[arm], preds[arm] = stats, pred
            report[section][name] = table
            report["paired"][section][name] = {k: paired(p, preds["v8"]) for k, p in preds.items() if k != "v8"}
            labeled = [gold[r.id] for r in rows if r.id in gold]
            if name in LAYERED:
                if len(labeled) != len(rows):
                    raise ValueError("Missing field labels")
                truth = {r.id: {k: getattr(r, k) for k in six.TASKS} for r in rows}
                measures = {k: six.layer_metrics(rows, truth, output, recipes[k]) for k, output in layers.items()}
                for version, baseline in old["layers"].get(name, {}).items():
                    if measures[version] != baseline:
                        raise ValueError("Changed previous eligibility scores")
                report["layers"][name] = measures
                report["controlled"][name] = controlled(labeled, vs, ts, xs, chosen, recipes["v8"])
                report["ablations"][name] = ablate(labeled, xs, layers, recipes)
                report["proposalChanges"][name] = gains(labeled, layers["v7"], layers["v8"])
                scope = "extraction"
            else:
                labeled = [replace(r, ready=None) for r in labeled if r.event]
                scope = "annotatedOnly"
            if labeled:
                native = {k: scores.extraction(labeled, layers[k]) for k in NATIVE}
                if name in old[scope] and old[scope][name] != native["v7"]:
                    raise ValueError(f"V7 extraction changed on {name}")
                report[scope][name] = native
    for k, output in layers.items():
        reviews = six.reviews(sections["groups"], output, recipes[k])
        if k != "v8" and reviews != old["earlierReviews"][k]:
            raise ValueError("Changed historical ratings")
        report["earlierReviews"][k] = reviews
    report["original"] = {k: v7_original.report(sections["groups"], layers[k]) for k in NATIVE}
    if report["original"]["v7"] != old["original"]:
        raise ValueError("Changed V7 public or Swift results")
    return report


def export(directory, report, sections, gold, vs, ts, layers, native=NATIVE):
    directory.mkdir(parents=True, exist_ok=True)
    prior.summary_csv(directory / "intent.csv", report, sections, vs)

    def write(name, columns, rows):
        with (directory / name).open("x", encoding="utf-8", newline="") as f:
            writer = csv.writer(f, lineterminator="\n")
            writer.writerow(columns)
            writer.writerows(rows)

    metrics = ["total", "captured", "false", "missed", "held", "precision", "recall", "routingAccuracy"]
    recognition = []
    for arm, earlier in report["earlierReviews"].items():
        samples = [(key, "writer", table[arm]) for key, table in report["layers"].items()]
        for key, entry in earlier.items():
            samples.extend((key, "reviewer" + str(i), group) for i, group in enumerate(entry["raters"], 1))
        for name, source, table in samples:
            for task in six.TASKS:
                recognition.append([name, source, arm, task, *(table[task][k] for k in metrics)])
    write("recognition.csv", ["dataset", "labels", "model", "task", *metrics], recognition)
    cols = ["total", "required", "emitted", "captured", "false", "missed", "wrong", "held", "correct",
            "precision", "recall", "accuracy", "f1"]
    field_rows = []
    for scope in ("extraction", "annotatedOnly", "controlled", "ablations"):
        for name, stats in report[scope].items():
            for arm, table in stats.items():
                if scope in ("controlled", "ablations"):
                    table = {"proposal": table}
                for task, entry in table.items():
                    if "required" in entry:
                        field_rows.append([name, scope, arm, task, *(entry[k] for k in cols)])
    write("extraction.csv", ["dataset", "scope", "model_or_gate", "task", *cols], field_rows)

    columns = ["dataset", "id", "expected"] + [f"{arm}_{k}" for arm in vs for k in ("top", "decision")]
    columns += ["event_expected", "ready_expected", "reason_expected"]
    columns += [f"{arm}_{k}" for arm in layers for k in six.TASKS] + [f"{arm}_reason" for arm in native]
    columns += [f"{k}_{suffix}" for k in v7_data.FIELDS for suffix in
                ["expected", *(name for arm in native for name in (arm, arm+"_offsets"))]]
    rows = []
    swift = v7_original.regression_labels(sections["groups"]["regression"])
    for group, cases in (sections["groups"] | sections["development"]).items():
        for r in cases:
            row = [group, r.id, r.label]
            for arm in vs:
                v = vs[arm][r.id]
                row.extend((top(v), decision(v, ts[arm])))
            row.extend(getattr(r, key, "") for key in ("event", "ready", "reason"))
            row.extend(int(output[r.id][task]) for output in layers.values() for task in six.TASKS)
            row.extend(layers[k][r.id]["reason"] for k in native)
            for j, k in enumerate(v7_data.FIELDS):
                row.append(getattr(gold[r.id], k) if r.id in gold else swift.get(r.id, ("N/A",)*3)[j])
                for arm in native:
                    s = layers[arm][r.id]["spans"][k]
                    row.extend((r.text[s["start"]:s["end"]] if s else "",
                                f'{s["start"]}:{s["end"]}' if s else ""))
            rows.append(["'" + v if isinstance(v, str) and v.lstrip().startswith(("=", "+", "-", "@")) else v
                         for v in row])
    write("cases.csv", columns, rows)


def run(source, check, directory):
    verify(data.V8)
    data.audit()
    sections, a, b, multi = datasets(source, check)
    gold = seven.annotate(sections)
    rows = unique_rows(sections)
    print("Scoring", len(rows), "unique messages", flush=True)
    vs, ts, layers, recipes, xs, chosen = predict(rows, a, b, multi)
    report = compare(sections, gold, vs, ts, layers, recipes, xs, chosen)
    publish(REPORT, results(report), check)
    if directory:
        export(directory, report, sections, gold, vs, ts, layers)
    for name, table in report["extraction"].items():
        print(name, *(f"{k} {v['proposal']['captured']}/{v['proposal']['required']} +{v['proposal']['false']}"
                      for k, v in table.items()))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--export", type=Path)
    args = parser.parse_args()
    run(args.source, args.check, args.export)
