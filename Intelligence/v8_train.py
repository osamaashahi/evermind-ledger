"""V8 model selection. Only the six development views enter this module."""
import argparse
from itertools import product
from pathlib import Path

from dataset import LABELS
from train import RESULTS, publish, results, top
import v6_train as six
import v7_data
import v7_metrics
from v7_model import values
import v7_train
import v8_data
import v8_model as model

REPORT = RESULTS / "v8_validation.json"
GRID = (0., .25, .5, .75, 1.)


def weights(n):
    return (ws for ws in product(GRID, repeat=n) if sum(ws) == 1.)


def intent_trials(dev, xs):
    for ws in weights(2):
        for method in (("linear", "log") if 1 not in ws else ("linear",)):
            config = dict(weights=ws, method=method)
            groups = {}
            for name, rows in dev.items():
                examples, correct = [], 0
                for r in rows:
                    vec = model.intent(xs[r.id], config)
                    winner = top(vec)
                    correct += winner == r.label
                    examples.append((r.label == "purchase", vec[0] if winner == "purchase" else 0.))
                groups[name] = examples, correct
            yield six.select_cutoff(config, groups)


def event_trials(dev, xs):
    for ws in weights(3):
        config = dict(weights=ws)
        groups = {name: ([(r.event, model.event_score(xs[r.id], config)) for r in rows], None)
                  for name, rows in dev.items()}
        yield six.select_cutoff(config, groups)


def field_trials(dev, xs):
    # Compare whole records on annotated development payments. A hold is a miss.
    for joint, context in product(GRID, (0., .5, 1., 1.5)):
        config = dict(joint=joint, context=context)
        groups = {}
        for name, rows in dev.items():
            pairs = [(r.fields(), values(r.text, model.fields(xs[r.id], config))) for r in rows]
            stats = v7_metrics.metric((y, p if any(p.values()) else None) for y, p in pairs)
            groups[name] = dict(precision=stats["precision"], recall=stats["recall"],
                                routingAccuracy=stats["accuracy"], captured=stats["captured"],
                                missed=stats["missed"], false=stats["false"])
        yield dict(config=config, bySet=groups, rank=six.rank(list(groups.values())))


def proposal_trial(groups, config):
    # Sorted sweeps count eligibility separately from strict payload matches.
    stats = {cutoff: {} for cutoff in six.CUTOFFS}
    for name, data in groups.items():
        rows = sorted(data, reverse=True)
        positives = sum(y for _, y, _ in rows)
        sent = eligible = exact = 0
        for cutoff in reversed(six.CUTOFFS):
            while sent < len(rows) and rows[sent][0] >= cutoff:
                _, y, ok = rows[sent]
                sent += 1
                eligible += y
                exact += ok
            n = len(rows)
            good_holds = n - positives - (sent-eligible)
            stats[cutoff][name] = dict(captured=exact, false=sent-exact, missed=positives-exact,
                                      precision=exact/max(1, sent), recall=exact/positives,
                                      routingAccuracy=(exact+good_holds)/n, eligible=eligible)
    rank, cutoff = min((six.rank(list(groups.values())), t) for t, groups in stats.items())
    return dict(config=dict(config, cutoff=cutoff), rank=rank, bySet=stats[cutoff])


def ready_trials(dev, xs, event, fields):
    prepared = {}
    for name, rows in dev.items():
        data = []
        for r in rows:
            x = xs[r.id]
            spans = model.fields(x, fields)
            detected = model.event_score(x, event) >= event["cutoff"]
            data.append((r.ready, bool(r.ready and values(r.text, spans) == r.fields()), x, spans, detected))
        prepared[name] = data
    for ws, confidence in product(weights(4), (0., .25, .5, 1.)):
        config = dict(weights=ws, confidence=confidence)
        groups = {name: [(model.eligibility(x, spans, config) if detected else 0., y, ok)
                         for y, ok, x, spans, detected in rows] for name, rows in prepared.items()}
        yield proposal_trial(groups, config)


def select(dev, xs):
    marked = v7_data.labeled(sum((g for k, g in dev.items() if k not in ("dev7", "dev8")), []),
                             "development_offsets.csv")
    earlier = {r.id: r for r in marked}
    layered = {name: dev[name] for name in ("layeredDev", "dev7", "dev8")}
    previous = [r for r in marked if r.ready is None]
    positives = dict(previous=previous)
    for name, rows in layered.items():
        positives[name] = [earlier.get(r.id, r) for r in rows if r.event]
        layered[name] = [earlier.get(r.id, r) for r in rows]

    def order(trials):
        return sorted(trials, key=lambda t: t["rank"])

    hist = dict(intent=order(intent_trials(dev, xs)), event=order(event_trials(layered, xs)),
                fields=order(field_trials(positives, xs)))
    chosen = {k: t[0]["config"] for k, t in hist.items()}
    hist["ready"] = order(ready_trials(layered, xs, chosen["event"], chosen["fields"]))
    return dict(chosen, ready=hist["ready"][0]["config"], labels=LABELS), hist


def run(source, check):
    dev = v8_data.development()
    inputs = model.infer(sum(dev.values(), []), v7_train.inputs(dev, source))
    recipe, history = select(dev, inputs)
    publish(model.RECIPE, results(recipe), check)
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
