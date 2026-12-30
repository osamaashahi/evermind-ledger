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
from v7_model import values
import v7_metrics as scores
import v7_original
import v8_data
import v8_evaluate as eight
import v10_evaluate as ten
import v11_data as data
import v11_model as model
import v11_network as net
import v10_roles
from V8.verify_archive import verify

SCORES = RESULTS / "v11_scores.jsonl"
REPORT = RESULTS / "v11_evaluation.json"
LAYERED = (*ten.LAYERED, "public11", "publicDev11", "written11", "spoken11", "allLayered11", "allPublic11")
NEW = ("control11", "joint11", "verified11", "hybrid11")
NATIVE = (*ten.NATIVE, *NEW)


def datasets(source, check):
    sections, a, b, multi = ten.datasets(None, True)
    groups = sections["groups"]
    aggregate = sections["aggregate"]
    groups["public11"] = data.load("public")
    sections["development"]["publicDev11"] = data.load("dev")
    for name, prefix in (("written11", "V11P"), ("spoken11", "V11D")):
        sections["subgroups"][name] = [r for r in groups["public11"] if r.id.startswith(prefix)]
    aggregate["allTests11"] = sum(groups.values(), [])
    aggregate["allLayered11"] = sum((rs for k, rs in groups.items() if k in LAYERED), [])
    aggregate["allPublic11"] = aggregate["allPublic10"] + groups["public11"]
    rows = groups["public11"] + sections["development"]["publicDev11"]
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
    vs, ts, layers, recipes, previous, _, old_control = ten.predict(rows, a, b, multi)
    recipes.update(json.loads(model.RECIPE.read_bytes()))
    recipes["control11"] = recipes["joint11"]
    with tempfile.TemporaryDirectory() as tmp:
        binary = Path(tmp) / "net"
        net.compile_net(binary)
        control = model.infer(rows, net.predict(binary, rows, False), previous, False)
        xs = model.infer(rows, net.predict(binary, rows), previous)
    networks = ten.networks(previous, old_control)
    for name in NEW:
        source = networks[name] = control if name == "control11" else xs
        recipe = recipes[name]
        vs[name], layers[name], ts[name] = {}, {}, recipe["intent"]["cutoff"]
        for row in rows:
            vec, out = model.classify(source[row.id], recipe)
            validate(row, vec)
            scores.check_output(row, out)
            vs[name][row.id], layers[name][row.id] = vec, out
    return vs, ts, layers, recipes, xs, networks


def controlled(rows, vs, ts, xs, recipe):
    chosen = {r.id: model.choose(xs[r.id], recipe["ready"]) for r in rows}

    def score(row, arm):
        value, spans = chosen[row.id]
        route = decision(vs[arm][row.id], ts[arm]) == "purchase"
        return scores.proposal(row, dict(ready=route and value >= recipe["ready"]["cutoff"], spans=spans))

    return {k: scores.metric(score(r, k) for r in rows) for k in vs}


def ablate(rows, xs, recipe):
    # Leave the event and proposal cutoffs untouched. Removing the legacy prior
    # also removes the legacy event vote. Held records never count as proposals.
    variants = dict(noVerifier=dict(recipe, ready=dict(recipe["ready"], checker=0.)),
                    noPrior=dict(recipe, event=dict(recipe["event"], prior=0.),
                                 fields=dict(recipe["fields"], item=0., amount=0.),
                                 ready=dict(recipe["ready"], prior=0.)))
    return {name: scores.metric(scores.proposal(r, model.classify(xs[r.id], cfg)[1]) for r in rows)
            for name, cfg in variants.items()}


def funnel(rows, xs, recipe):
    """First failing stage for each eligible message, at the frozen cutoff."""
    counts = dict(required=0, unsafe=0, absentFromShortlist=0, eventMiss=0,
                  outranked=0, belowCutoff=0, exact=0)
    for row in rows:
        if not row.ready:
            continue
        counts["required"] += 1
        x = xs[row.id]
        if not x.single:
            counts["unsafe"] += 1
        elif not any(row.text[slice(*c.item)] == row.item and row.text[slice(*c.paid)] == row.paid
                     and not row.bill for c in x.candidates):
            counts["absentFromShortlist"] += 1
        elif model.event_score(x, recipe["event"]) < recipe["event"]["cutoff"]:
            counts["eventMiss"] += 1
        else:
            value, spans = model.choose(x, recipe["ready"])
            if not spans or values(row.text, spans) != row.fields():
                counts["outranked"] += 1
            elif value < recipe["ready"]["cutoff"]:
                counts["belowCutoff"] += 1
            else:
                counts["exact"] += 1
    return counts


def compare(sections, gold, vs, ts, layers, recipes, xs, networks):
    old = json.loads(ten.REPORT.read_bytes())
    annotations = v10_roles.references()
    assets = (SCORES, *sorted(p for p in data.V11.iterdir() if p.suffix in (".bin", ".json", ".csv", ".cpp")))
    report = dict(hashes={p.name: prior.digest(p) for p in assets}, paired={}, proposalChanges={}, layers={},
                  earlierReviews={}, funnel={}, roles={}, extraction={}, controlled={}, annotatedOnly={}, ablations={})
    for section, groups in sections.items():
        report[section], report["paired"][section] = {}, {}
        for name, rows in groups.items():
            binary = (name in {"regression", "oldFixed", "priorAll", "priorV6", "priorV7", "priorV8",
                               "priorV9", "priorV10", "allTests10", "allTests11"} or len({r.label for r in rows}) == 1)
            table, preds = {}, {}
            for arm, vectors in vs.items():
                stats, pred = prior.summarize(rows, vectors, ts[arm], binary)
                if name in old[section] and arm not in NEW and stats != old[section][name][arm]:
                    raise ValueError(f"Changed intent result on {name} for {arm}")
                table[arm], preds[arm] = stats, pred
            report[section][name] = table
            report["paired"][section][name] = {k: paired(p, preds["hybrid11"]) for k, p in preds.items() if k != "hybrid11"}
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
                report["controlled"][name] = controlled(labeled, vs, ts, xs, recipes["hybrid11"])
                report["ablations"][name] = ablate(labeled, xs, recipes["hybrid11"])
                report["proposalChanges"][name] = eight.gains(labeled, layers["v9"], layers["hybrid11"])
                report["roles"][name] = v10_roles.evaluate(name, labeled, layers, networks,
                                                           NATIVE, annotations)
                report["funnel"][name] = {k: funnel(labeled, networks[k], recipes[k]) for k in NEW}
                scope = "extraction"
            else:
                labeled = [replace(r, ready=None) for r in labeled if r.event]
                scope = "annotatedOnly"
            if labeled:
                native = {k: scores.extraction(labeled, layers[k]) for k in NATIVE}
                if scope == "extraction":
                    for arm, cell in report["funnel"][name].items():
                        if cell["exact"] != native[arm]["proposal"]["captured"]:
                            raise ValueError("Shortlist and exact counts disagree")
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
    vs, ts, layers, recipes, xs, networks = predict(rows, a, b, multi)
    report = compare(sections, gold, vs, ts, layers, recipes, xs, networks)
    publish(REPORT, results(report), check)
    if directory:
        eight.export(directory, report, sections, gold, vs, ts, layers, NATIVE)
        v10_roles.export(directory, report, sections, networks, layers, NATIVE)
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
