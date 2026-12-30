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
import v9_evaluate as nine
import v10_data as data
import v10_model as model
import v10_network as net
import v10_roles
from V8.verify_archive import verify

SCORES = RESULTS / "v10_scores.jsonl"
REPORT = RESULTS / "v10_evaluation.json"
LAYERED = (*nine.LAYERED, "blind10", "public10", "publicDev10", "travel10", "communities10",
           "allLayered10", "allPublic10")
NEW = ("control10", "neural10", "v10")
NATIVE = (*nine.NATIVE, *NEW)


def datasets(source, check):
    sections, a, b, multi = nine.datasets(None, True)
    groups = sections["groups"]
    aggregate = sections["aggregate"]
    aggregate["priorV10"] = sum(groups.values(), [])
    groups["blind10"] = data.load("blind")
    groups["public10"] = data.load("public")
    sections["development"]["publicDev10"] = data.load("dev")
    for name, prefix in (("travel10", "V10T"), ("communities10", "V10P")):
        sections["subgroups"][name] = [r for r in groups["public10"] if r.id.startswith(prefix)]
    aggregate["allTests10"] = sum(groups.values(), [])
    aggregate["allLayered10"] = sum((rs for k, rs in groups.items() if k in LAYERED), [])
    aggregate["allPublic10"] = sum((groups[k] for k in ("archive", "public9", "public10")), [])
    rows = groups["blind10"] + groups["public10"] + sections["development"]["publicDev10"]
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
    prior_runs = nine.predict(rows, a, b, multi)
    vs, ts, layers, recipes, previous = prior_runs[:5]
    del prior_runs
    recipes.update(json.loads(model.RECIPE.read_bytes()))
    # Identical operating points for the two neural models. Only the data differ.
    recipes["control10"] = recipes["neural10"]
    with tempfile.TemporaryDirectory() as tmp:
        binary = Path(tmp) / "net"
        net.compile_net(binary)
        control = model.infer(rows, net.predict(binary, rows, False), previous)
        xs = model.infer(rows, net.predict(binary, rows), previous)
    chosen = {}
    for name in NEW:
        source = control if name == "control10" else xs
        recipe = recipes[name]
        vs[name], layers[name], ts[name] = {}, {}, recipe["intent"]["cutoff"]
        for row in rows:
            x = source[row.id]
            spans = model.fields(x, recipe["fields"])
            vec, out = model.classify(x, recipe, spans)
            validate(row, vec)
            scores.check_output(row, out)
            vs[name][row.id], layers[name][row.id] = vec, out
            if name == "v10":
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
    # Freeze every threshold and change only the stated source of evidence.
    def change(**changes):
        return dict(recipe, fields=dict(recipe["fields"], **changes))

    ws = list(recipe["ready"]["weights"])
    ws[2] = 0.
    total = sum(ws)
    no_role = change(role=0.)
    no_role["ready"] = dict(recipe["ready"], weights=[w/total if total else 0. for w in ws])
    variants = dict(noNewTraining=(control, recipe), noRoleEvidence=(xs, no_role),
                    noItemPrior=(xs, change(item=0.)), noAmountPrior=(xs, change(amount=0.)))
    return {name: scores.metric(scores.proposal(r, model.classify(table[r.id], cfg)[1]) for r in rows)
            for name, (table, cfg) in variants.items()}


def networks(xs, control):
    return {"control10": control, "neural10": xs, "v10": xs}


def compare(sections, gold, vs, ts, layers, recipes, xs, chosen, control):
    old = json.loads(nine.REPORT.read_bytes())
    annotations = v10_roles.references()
    assets = (SCORES, *sorted(p for p in data.V10.iterdir() if p.suffix in (".bin", ".json", ".csv", ".cpp")))
    report = dict(hashes={p.name: prior.digest(p) for p in assets}, paired={}, proposalChanges={}, layers={},
                  earlierReviews={}, roles={}, extraction={}, controlled={}, annotatedOnly={}, ablations={})
    for section, groups in sections.items():
        report[section], report["paired"][section] = {}, {}
        for name, rows in groups.items():
            binary = (name in {"regression", "oldFixed", "priorAll", "priorV6", "priorV7", "priorV8",
                               "priorV9", "priorV10", "allTests10"} or len({r.label for r in rows}) == 1)
            table, preds = {}, {}
            for arm, vectors in vs.items():
                stats, pred = prior.summarize(rows, vectors, ts[arm], binary)
                if name in old[section] and arm not in NEW and stats != old[section][name][arm]:
                    raise ValueError(f"Changed intent result on {name} for {arm}")
                table[arm], preds[arm] = stats, pred
            report[section][name] = table
            report["paired"][section][name] = {k: paired(p, preds["v10"]) for k, p in preds.items() if k != "v10"}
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
                report["controlled"][name] = controlled(labeled, vs, ts, xs, chosen, recipes["v10"])
                report["ablations"][name] = ablate(labeled, xs, control, recipes["v10"])
                report["proposalChanges"][name] = eight.gains(labeled, layers["v9"], layers["v10"])
                report["roles"][name] = v10_roles.evaluate(name, labeled, layers, networks(xs, control),
                                                           NATIVE, annotations)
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
        v10_roles.export(directory, report, sections, networks(xs, control), layers, NATIVE)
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
