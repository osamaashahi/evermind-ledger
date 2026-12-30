"""Frozen V7 replay. Earlier classifiers retain their thresholds and native task definitions."""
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
import v6_data
import v6_evaluate as six
import v6_model
import v6b
import v6b_evaluate as followup
import v7_data as data
import v7_fit
import v7_metrics as scores
import v7_model as model
import v7_original
import v7_spans

SCORES = RESULTS / "v7_scores.jsonl"
REPORT = RESULTS / "v7_evaluation.json"
LAYERED = ("blind6", "blind6b", "blind7", "layeredDev", "dev7")


def replay(rows, source, check):
    if source:
        original = source / "model_weights.json"
        if prior.digest(original) != MODEL_HASH:
            raise ValueError("Original independent weights changed")
        arrays = [v5_base.predict(source, path, rows) for path in (original, v5_base.CONTROL, v6_model.NB)]
        lines = [packed([r.id, *vs]) for r, *vs in zip(rows, *arrays, strict=True)]
        publish(SCORES, "\n".join(lines) + "\n", check)
    vectors = [{}, {}, {}]
    for r, line in zip(rows, SCORES.read_text().splitlines(), strict=True):
        key, *channels = json.loads(line)
        if key != r.id:
            raise ValueError("Changed V7 replay order")
        for dest, v in zip(vectors, channels, strict=True):
            validate(r, v)
            dest[key] = v
    return vectors


def datasets(source, check):
    sections, a, b = six.datasets()
    multi = six.replay(unique_rows(sections), a, b, None, True)
    groups = sections["groups"]
    rows = groups["blind6b"] = v6_data.read("followup")
    sections["aggregate"]["priorV7"] = sum(groups.values(), [])
    groups["blind7"] = data.load("blind")
    sections["development"]["dev7"] = data.load("dev")
    old = followup.replay(rows, None, True)
    new = replay(groups["blind7"] + sections["development"]["dev7"], source, check)
    for scoreset, x, y in zip((a, b, multi), old, new, strict=True):
        scoreset.update(x | y)
    return sections, a, b, multi


def annotate(sections):
    groups, dev = sections["groups"], sections["development"]
    sources = sum(groups.values(), [])
    gold = {}
    swift = {r.id for r in groups["regression"]}
    for rows, filename in ((sources, "test_offsets.csv"), (sum(dev.values(), []), "development_offsets.csv")):
        expected = {r.id for r in rows if not isinstance(r, data.Example)
                    and r.id not in swift and getattr(r, "event", r.label == "purchase")}
        marked = data.labeled(rows, filename)
        if set(r.id for r in marked) != expected:
            raise ValueError(f"Changed annotation membership for {filename}")
        gold.update({r.id: r for r in marked})
    for r in sources + sum(dev.values(), []):
        if isinstance(r, data.Example):
            gold[r.id] = r
        elif isinstance(r, v6_data.Example) and not r.event:
            gold[r.id] = data.Example(r.id, r.label, r.text, 0, 0, "", "", "", "")
    return gold


def predict(rows, a, b, multi):
    v6 = json.loads(v6_model.RECIPE.read_bytes())
    evidence = json.loads(v6b.WEIGHTS.read_bytes())
    v7 = json.loads(v7_fit.RECIPE.read_bytes())
    recipes = dict(v6=v6, v6b=dict(v6, ready=evidence["config"]), v7=v7)
    vs, ts, base, _ = six.score(rows, a, b, multi, v6)
    update = {r.id: v6b.refine(base[r.id], v6b.evidence(evidence, r.text), evidence["config"]) for r in rows}
    xs = model.infer(rows, vs["v6"], base)
    # V6B changes readiness only. Make the identical intent baseline explicit.
    vs.update(v6b=vs["v6"], v7={})
    ts.update(v6b=ts["v6"], v7=v7["intent"]["cutoff"])
    outputs = {}
    for r in rows:
        v, out = model.classify(xs[r.id], v7)
        validate(r, v)
        scores.check_output(r, out)
        vs["v7"][r.id], outputs[r.id] = v, out
    return vs, ts, dict(v6=base, v6b=update, v7=outputs), recipes, xs


def compare(sections, gold, vs, ts, layers, recipes, xs):
    old = json.loads(six.REPORT.read_bytes())
    second = json.loads(followup.REPORT.read_bytes())
    assets = (v7_fit.HEADS, v7_fit.WHY, v7_spans.SPANS, v7_fit.RECIPE, SCORES,
              *sorted(data.V7.glob("*.csv")))
    report = dict(hashes={p.name: prior.digest(p) for p in assets}, paired={}, layers={},
                  earlierReviews={}, extraction={}, controlled={}, annotatedOnly={})
    for section, groups in sections.items():
        report[section], report["paired"][section] = {}, {}
        for name, rows in groups.items():
            binary = name in {"regression", "oldFixed", "priorAll", "priorV6", "priorV7"} or len({r.label for r in rows}) == 1
            reference = second["intent"] if name == "blind6b" else old[section].get(name, {})
            table, preds = {}, {}
            for arm, vectors in vs.items():
                stats, pred = prior.summarize(rows, vectors, ts[arm], binary)
                if arm in reference and stats != reference[arm]:
                    raise ValueError(f"Changed intent result on {name} for {arm}")
                table[arm], preds[arm] = stats, pred
            report[section][name] = table
            report["paired"][section][name] = {k: paired(p, preds["v7"]) for k, p in preds.items() if k != "v7"}
            labeled = [gold[r.id] for r in rows if r.id in gold]
            if name in LAYERED:
                if len(labeled) != len(rows):
                    raise ValueError("Missing field labels")
                truth = {r.id: {k: getattr(r, k) for k in six.TASKS} for r in rows}
                measures = {k: six.layer_metrics(rows, truth, output, recipes[k]) for k, output in layers.items()}
                for version in ("v6", "v6b"):
                    if name in second["layers"] and measures[version] != second["layers"][name][version]:
                        raise ValueError("Changed earlier evaluation of eligibility")
                report["layers"][name] = measures
                report["extraction"][name] = scores.extraction(labeled, layers["v7"])
                report["controlled"][name] = scores.controlled(labeled, vs, ts, xs, recipes["v7"])
            elif labeled:
                # Older intent-only positives with offsets. Do not impute missing labels for negatives.
                positives = [replace(r, ready=None) for r in labeled if r.event]
                if positives:
                    report["annotatedOnly"][name] = scores.extraction(positives, layers["v7"])
    for arm, output in layers.items():
        reviews = six.reviews(sections["groups"], output, recipes[arm])
        if arm in ("v6", "v6b") and reviews != (old if arm == "v6" else second)["earlierReviews"]:
            raise ValueError("Changed ratings on earlier messages")
        report["earlierReviews"][arm] = reviews
    report["original"] = v7_original.report(sections["groups"], layers["v7"])
    return report


def export(directory, report, sections, gold, vs, ts, layers):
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
    for scope in ("extraction", "annotatedOnly", "controlled"):
        for name, stats in report[scope].items():
            for task, entry in stats.items():
                if "required" not in entry:
                    continue
                arm = task if scope == "controlled" else "v7"
                field_rows.append([name, scope, arm, "proposal" if scope == "controlled" else task,
                                   *(entry[k] for k in cols)])
    write("extraction.csv", ["dataset", "scope", "gate", "task", *cols], field_rows)
    # Case review references the licensed source by ID. Keep raw text and predicted words local.
    columns = ["dataset", "id", "expected"] + [f"{arm}_{k}" for arm in vs for k in ("top", "decision")]
    columns += ["event_expected", "ready_expected", "reason_expected"]
    columns += [f"{arm}_{k}" for arm in layers for k in six.TASKS] + ["reason"]
    columns += [f"{k}_{suffix}" for k in data.FIELDS for suffix in ("expected", "predicted", "offsets")]
    rows = []
    swift = v7_original.regression_labels(sections["groups"]["regression"])
    for group, cases in (sections["groups"] | sections["development"]).items():
        for r in cases:
            row = [group, r.id, r.label]
            for arm in vs:
                v = vs[arm][r.id]
                row.extend((top(v), decision(v, ts[arm])))
            out = layers["v7"][r.id]
            actual = model.values(r.text, out["spans"])
            row.extend(getattr(r, key, "") for key in ("event", "ready", "reason"))
            row.extend(int(output[r.id][task]) for output in layers.values() for task in six.TASKS)
            row.append(out["reason"])
            for j, k in enumerate(data.FIELDS):
                s = out["spans"][k]
                expected = getattr(gold[r.id], k) if r.id in gold else swift.get(r.id, ("N/A",)*3)[j]
                row.extend((expected, actual[k], f'{s["start"]}:{s["end"]}' if s else ""))
            # Neutralize spreadsheet formulas in any source-derived strings.
            rows.append(["'" + v if isinstance(v, str) and v.lstrip().startswith(("=", "+", "-", "@")) else v
                         for v in row])
    write("cases.csv", columns, rows)


def evaluate(source, check, directory):
    data.audit()
    sections, a, b, multi = datasets(source, check)
    gold = annotate(sections)
    rows = unique_rows(sections)
    print("Scoring", len(rows), "unique messages", flush=True)
    vs, ts, layers, recipes, xs = predict(rows, a, b, multi)
    report = compare(sections, gold, vs, ts, layers, recipes, xs)
    publish(REPORT, results(report), check)
    if directory:
        export(directory, report, sections, gold, vs, ts, layers)
    for name, table in report["extraction"].items():
        print(name, *(f"{k} {table[k]['captured']}/{table[k]['required']} +{table[k]['false']}"
                      for k in (*data.FIELDS, "proposal")))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, help="reviewed predictor directory to reproduce new scores")
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--export", type=Path, help="directory for new CSV files")
    args = parser.parse_args()
    evaluate(args.source, args.check, args.export)
