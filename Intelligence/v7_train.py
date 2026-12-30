"""Select V7 operating points strictly on development partitions."""
import argparse
from itertools import product
import json
from pathlib import Path

from dataset import LABELS
from train import RESULTS, publish, results, top
import v5_base
import v6_model
import v6_train as six
import v7_data as data
from v7_fit import RECIPE
import v7_model as model

REPORT = RESULTS / "v7_validation.json"
WEIGHTS = (0., .25, .5, .75, 1.)


def inputs(dev, source):
    rows = sum(dev.values(), [])
    multi = dict(zip((r.id for r in rows), v5_base.predict(source, v6_model.NB, rows), strict=True))
    recipe = json.loads(v6_model.RECIPE.read_bytes())
    if recipe["intent"]["weights"][:2] != [0., 0.]:
        raise ValueError("Unexpected V6 components")
    empty = dict.fromkeys(multi)
    predictions = six.infer(rows, empty, empty, multi)
    vectors, base = {}, {}
    for r in rows:
        vectors[r.id], base[r.id] = six.classify(predictions[r.id], recipe)
    return model.infer(rows, vectors, base)


def span_trials(name, groups, xs):
    # Field selection is conditional on the known event. Incorrect copies cost a
    # miss AND a false positive. End-to-end evaluation includes routing errors.
    cases = {}
    for group, rows in groups.items():
        values = []
        for r in rows:
            span = xs[r.id].spans[name]
            score = span["score"] if span else 0.
            guess = r.text[span["start"]:span["end"]] if span else ""
            values.append((getattr(r, name), guess, score))
        if any(y for y, _, _ in values):
            cases[group] = values
    trials = []
    for cutoff in six.CUTOFFS:
        by_set = {}
        for group, values in cases.items():
            yes = sum(bool(y) for y, _, _ in values)
            sent = sum(p >= cutoff for _, _, p in values)
            tp = sum(p >= cutoff and guess == y for y, guess, p in values)
            exact = sum(y == (guess if p >= cutoff else "") for y, guess, p in values)
            by_set[group] = dict(total=len(values), captured=tp, false=sent-tp, missed=yes-tp,
                                 precision=tp/max(1, sent), recall=tp/yes, routingAccuracy=exact/len(values))
        trials.append(dict(rank=six.rank(list(by_set.values())), config=cutoff, bySet=by_set))
    return sorted(trials, key=lambda t: t["rank"])


def select(dev, xs):
    trials = []
    for w in WEIGHTS:
        for method in (("linear", "log") if 0 < w < 1 else ("linear",)):
            config = dict(weights=[1-w, w], method=method)
            groups = {}
            for name, rows in dev.items():
                examples, correct = [], 0
                for r in rows:
                    v = model.intent(xs[r.id], config)
                    winner = top(v)
                    correct += winner == r.label
                    examples.append((r.label == "purchase", v[0] if winner == "purchase" else 0.))
                groups[name] = examples, correct
            trials.append(six.select_cutoff(config, groups))
    history = dict(intent=sorted(trials, key=lambda t: t["rank"]))
    layered = {name: dev[name] for name in ("layeredDev", "dev7")}
    trials = []
    for w in WEIGHTS:
        config = dict(weight=w)
        groups = {name: ([(r.event, model.event_score(xs[r.id], config)) for r in rows], None)
                  for name, rows in layered.items()}
        trials.append(six.select_cutoff(config, groups))
    history["event"] = sorted(trials, key=lambda t: t["rank"])
    event = history["event"][0]["config"]
    positives = dict(previous=data.labeled(sum((g for k, g in dev.items() if k != "dev7"), []),
                                           "development_offsets.csv"),
                     dev7=[r for r in dev["dev7"] if r.event])
    for k in data.FIELDS:
        history[k] = span_trials(k, positives, xs)
    spans = {k: history[k][0]["config"] for k in data.FIELDS}
    trials = []
    for weights in product(WEIGHTS, repeat=3):
        if sum(weights) != 1:
            continue
        config = dict(weights=weights)
        groups = {}
        for name, rows in layered.items():
            examples = []
            for r in rows:
                x = xs[r.id]
                detected = model.event_score(x, event) >= event["cutoff"]
                p = model.ready_score(x, detected, model.select_spans(x, spans), config)
                examples.append((r.ready, p))
            groups[name] = examples, None
        trials.append(six.select_cutoff(config, groups))
    history["ready"] = sorted(trials, key=lambda t: t["rank"])
    recipe = dict(labels=LABELS, spans=spans, intent=history["intent"][0]["config"],
                  event=event, ready=history["ready"][0]["config"])
    return recipe, history


def run(source, check):
    dev = data.development()
    recipe, history = select(dev, inputs(dev, source))
    publish(RECIPE, results(recipe), check)
    publish(REPORT, results(history), check)
    print(recipe)
    for task, trials in history.items():
        print(task, [(k, round(v["precision"], 4), round(v["recall"], 4))
                     for k, v in trials[0]["bySet"].items()])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    run(args.source, args.check)
