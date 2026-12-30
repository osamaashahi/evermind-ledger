"""Paired comparisons of frozen models. Test messages never affect fitting or selection."""
import argparse
from dataclasses import replace
import json
import tempfile
from pathlib import Path

from independent_evaluate import MODEL_HASH, unique_rows, validate
from model import decision
from train import RESULTS, packed, publish, results
from v4_evaluate import paired
import v5_base
import v5_evaluate as prior
import v6_evaluate as six
import v6_model
import v7_data
import v7_evaluate as seven
import v7_metrics as scores
import v7_original
import v8_data
import v8_evaluate as eight
import v9_data as data
import v9_model as model
import v9_network as net
from V8.verify_archive import verify

SCORES = RESULTS / "v9_scores.jsonl"
REPORT = RESULTS / "v9_evaluation.json"
LAYERED = (*eight.LAYERED, "blind9", "public9", "publicDev9", "travel9", "communities9", "allLayered9")
NEW = ("control9", "neural9", "v9")
NATIVE = (*eight.NATIVE, *NEW)


def datasets(source, check):
    sections, a, b, multi = eight.datasets(None, True)
    groups = sections["groups"]
    sections["aggregate"]["priorV9"] = sum(groups.values(), [])
    groups["blind9"] = data.load("blind")
    groups["public9"] = data.load("public")
    sections["development"]["publicDev9"] = data.load("dev")
    for name, prefix in (("travel9", "V9T"), ("communities9", "V9P")):
        sections["subgroups"][name] = [r for r in groups["public9"] if r.id.startswith(prefix)]
    sections["aggregate"]["allLayered9"] = sum((rs for k, rs in groups.items() if k in LAYERED), [])
    rows = groups["blind9"] + groups["public9"] + sections["development"]["publicDev9"]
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
    vs, ts, layers, recipes, previous, _ = eight.predict(rows, a, b, multi)
    recipes.update(json.loads(model.RECIPE.read_bytes()))
    # Identical operating points for the two neural models. Only the data differ.
    recipes["control9"] = recipes["neural9"]
    with tempfile.TemporaryDirectory() as tmp:
        binary = Path(tmp) / "net"
        net.compile_net(binary)
        control = model.infer(rows, net.predict(binary, rows, False), previous, False)
        xs = model.infer(rows, net.predict(binary, rows), previous)
    chosen = {}
    for name in NEW:
        source = control if name == "control9" else xs
        recipe = recipes[name]
        vs[name], layers[name], ts[name] = {}, {}, recipe["intent"]["cutoff"]
        for row in rows:
            x = source[row.id]
            spans = model.fields(x, recipe["fields"])
            vec, out = model.classify(x, recipe, spans)
            validate(row, vec)
            scores.check_output(row, out)
            vs[name][row.id], layers[name][row.id] = vec, out
            if name == "v9":
                chosen[row.id] = spans
    return vs, ts, layers, recipes, xs, chosen, control


def controlled(rows, vs, ts, xs, chosen, recipe):
    def score(row, arm):
        spans = chosen[row.id]
        route = decision(vs[arm][row.id], ts[arm]) == "purchase"
        score = model.eligibility(xs[row.id], spans, recipe["ready"])
        return scores.proposal(row, dict(ready=route and score >= recipe["ready"]["cutoff"], spans=spans))

    return {k: scores.metric(score(r, k) for r in rows) for k in vs}


def ablate(rows, xs, control, recipe):
    # The same thresholds are applied even after removing an information source.
    def neutral(cfg, index):
        ws = list(cfg["weights"])
        ws[index] = 0.
        total = sum(ws)
        return dict(cfg, weights=[w/total if total else 0. for w in ws])

    variants = dict(noNewTraining=(control, recipe),
                    noVerifier=(xs, dict(recipe, ready=neutral(recipe["ready"], 3))),
                    noFieldPrior=(xs, dict(recipe, fields=dict(item=0., amount=0.))),
                    noEventPrior=(xs, dict(recipe, event=dict(recipe["event"], prior=0.))))
    return {name: scores.metric(scores.proposal(r, model.classify(table[r.id], cfg)[1]) for r in rows)
            for name, (table, cfg) in variants.items()}


def compare(sections, gold, vs, ts, layers, recipes, xs, chosen, control):
    old = json.loads(eight.REPORT.read_bytes())
    assets = (SCORES, *sorted(p for p in data.V9.iterdir() if p.suffix in (".bin", ".json", ".csv", ".cpp")))
    report = dict(hashes={p.name: prior.digest(p) for p in assets}, paired={}, proposalChanges={}, layers={},
                  earlierReviews={}, extraction={}, controlled={}, annotatedOnly={}, ablations={})
    for section, groups in sections.items():
        report[section], report["paired"][section] = {}, {}
        for name, rows in groups.items():
            binary = name in {"regression", "oldFixed", "priorAll", "priorV6", "priorV7", "priorV8", "priorV9"} or len({r.label for r in rows}) == 1
            table, preds = {}, {}
            for arm, vectors in vs.items():
                stats, pred = prior.summarize(rows, vectors, ts[arm], binary)
                if name in old[section] and arm not in NEW and stats != old[section][name][arm]:
                    raise ValueError(f"Changed intent result on {name} for {arm}")
                table[arm], preds[arm] = stats, pred
            report[section][name] = table
            report["paired"][section][name] = {k: paired(p, preds["v9"]) for k, p in preds.items() if k != "v9"}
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
                report["controlled"][name] = controlled(labeled, vs, ts, xs, chosen, recipes["v9"])
                report["ablations"][name] = ablate(labeled, xs, control, recipes["v9"])
                report["proposalChanges"][name] = eight.gains(labeled, layers["v8"], layers["v9"])
                scope = "extraction"
            else:
                labeled = [replace(r, ready=None) for r in labeled if r.event]
                scope = "annotatedOnly"
            if labeled:
                native = {k: scores.extraction(labeled, layers[k]) for k in NATIVE}
                for k, earlier in old[scope].get(name, {}).items():
                    if earlier != native[k]:
                        raise ValueError(f"{k} extraction changed on {name}")
                report[scope][name] = native
    for k, output in layers.items():
        reviews = six.reviews(sections["groups"], output, recipes[k])
        if k not in NEW and reviews != old["earlierReviews"][k]:
            raise ValueError("Changed historical ratings")
        report["earlierReviews"][k] = reviews
    report["original"] = {k: v7_original.report(sections["groups"], layers[k]) for k in NATIVE}
    if any(report["original"][k] != v for k, v in old["original"].items()):
        raise ValueError("Changed historical public or Swift results")
    return report


def run(source, check, directory):
    verify(v8_data.V8)
    data.audit()
    sections, a, b, multi = datasets(source, check)
    gold = seven.annotate(sections)
    rows = unique_rows(sections)
    print("Scoring", len(rows), "unique messages", flush=True)
    vs, ts, layers, recipes, xs, chosen, control = predict(rows, a, b, multi)
    report = compare(sections, gold, vs, ts, layers, recipes, xs, chosen, control)
    publish(REPORT, results(report), check)
    if directory:
        eight.export(directory, report, sections, gold, vs, ts, layers, NATIVE)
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
