"""Choose neural-only and hybrid settings using only the seven development sets."""
import argparse
from itertools import product
from pathlib import Path
import tempfile

from dataset import LABELS
from train import RESULTS, publish, results, top
import v6_train as six
import v7_data
from v7_metrics import metric
from v7_model import values
import v7_train
import v8_model
from v8_train import proposal_trial, weights
import v9_data as data
import v9_model as model
import v9_network as net

REPORT = RESULTS / "v9_validation.json"
GRID = tuple(i/10 for i in range(11))


def intent_trials(dev, xs, hybrid):
    for prior in GRID if hybrid else (0.,):
        for method in (("linear", "log") if 0 < prior < 1 else ("linear",)):
            config = dict(weights=[1-prior, prior], method=method)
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


def event_trials(dev, xs, hybrid):
    for prior in GRID if hybrid else (0.,):
        config = dict(prior=prior)
        groups = {name: ([(r.event, model.event_score(xs[r.id], config)) for r in rows], None)
                  for name, rows in dev.items()}
        yield six.select_cutoff(config, groups)


def field_trials(dev, xs, hybrid):
    # At a majority prior the earlier span always wins if in the candidate set.
    for item, amount in product(GRID[:7] if hybrid else (0.,), repeat=2):
        config = dict(item=item, amount=amount)
        groups = {}
        for name, rows in dev.items():
            stats = metric((r.fields(), values(r.text, model.fields(xs[r.id], config))) for r in rows)
            groups[name] = dict(precision=stats["precision"], recall=stats["recall"],
                                routingAccuracy=stats["accuracy"], captured=stats["captured"],
                                missed=stats["missed"], false=stats["false"])
        yield dict(config=config, bySet=groups, rank=six.rank(list(groups.values())))


def ready_trials(dev, xs, hybrid, event, fields):
    prepared = {}
    for name, rows in dev.items():
        examples = []
        for r in rows:
            x = xs[r.id]
            spans = model.fields(x, fields)
            detected = model.event_score(x, event) >= event["cutoff"]
            exact = bool(r.ready and values(r.text, spans) == r.fields())
            examples.append((r.ready, exact, x, spans, detected))
        prepared[name] = examples
    for ws in weights(4):
        if not hybrid and any(ws[2:]):
            continue
        for confidence in (0., .25, .5, 1.):
            cfg = dict(weights=ws, confidence=confidence)
            groups = {k: [(model.eligibility(x, spans, cfg) if detected else 0., y, ok)
                          for y, ok, x, spans, detected in rows] for k, rows in prepared.items()}
            yield proposal_trial(groups, cfg)


def select(dev, xs, hybrid):
    full = ("layeredDev", "dev7", "dev8", "publicDev9")
    marked = v7_data.labeled(sum((g for k, g in dev.items() if k not in full[1:]), []),
                             "development_offsets.csv")
    earlier = {r.id: r for r in marked}
    layered = {name: [earlier.get(r.id, r) for r in dev[name]] for name in full}
    positives = dict(previous=[r for r in marked if r.ready is None])
    positives.update({name: [r for r in rows if r.event] for name, rows in layered.items()})

    def order(trials):
        return sorted(trials, key=lambda t: t["rank"])

    hist = dict(intent=order(intent_trials(dev, xs, hybrid)), event=order(event_trials(layered, xs, hybrid)),
                fields=order(field_trials(positives, xs, hybrid)))
    chosen = {k: t[0]["config"] for k, t in hist.items()}
    hist["ready"] = order(ready_trials(layered, xs, hybrid, chosen["event"], chosen["fields"]))
    return dict(chosen, ready=hist["ready"][0]["config"], labels=LABELS), hist


def run(source, check):
    dev = data.development()
    rows = sum(dev.values(), [])
    previous = v8_model.infer(rows, v7_train.inputs(dev, source))
    with tempfile.TemporaryDirectory() as tmp:
        binary = Path(tmp) / "net"
        net.compile_net(binary)
        inputs = model.infer(rows, net.predict(binary, rows), previous)
    recipes, histories = {}, {}
    for name in ("neural9", "v9"):
        recipe, history = select(dev, inputs, name == "v9")
        recipes[name], histories[name] = recipe, history
        print(name, recipe)
        for task, trials in history.items():
            print(task, [(k, round(v["precision"], 4), round(v["recall"], 4))
                         for k, v in trials[0]["bySet"].items()])
    publish(model.RECIPE, results(recipes), check)
    publish(REPORT, results(histories), check)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    run(args.source, args.check)
