"""Freeze settings using only historical and new development rows."""
import argparse
from itertools import product
import json
from pathlib import Path
from tempfile import TemporaryDirectory

from train import RESULTS, publish, results
import v7_data
from v7_model import values
from v8_train import proposal_trial
import v11_model
import v11_network as net
import v11_train
import v12_data as data
import v12_model as model

REPORT = RESULTS / "v12_validation.json"


def layered(dev):
    # The V6 field labels live in an offset file. Later groups carry them inline.
    dev = dict(dev)
    dev["publicDevelopment"] = sum((dev.pop("publicDev"+str(k)) for k in (9, 10, 11, 12)), [])
    full = ("layeredDev", "dev7", "dev8", "publicDevelopment")
    marked = v7_data.labeled(sum((g for k, g in dev.items() if k not in full[1:]), []),
                             "development_offsets.csv")
    earlier = {r.id: r for r in marked}
    return {name: [earlier.get(r.id, r) for r in dev[name]] for name in full}


def ready_trials(groups, xs, event, hybrid):
    priors = (.15, .3, .45, .6) if hybrid else (0.,)
    for prior, weight in product(priors, (.1, .2, .3, .4, .5, .6, .7, .8, .9)):
        cfg = dict(prior=prior, weight=weight, checker="full")
        prepared = {}
        for name, rows in groups.items():
            cases = []
            for r in rows:
                x = xs[r.id]
                detected = model.event_score(x, event) >= event["cutoff"]
                score, spans = model.choose(x, cfg) if detected else (0., None)
                exact = bool(r.ready and spans and values(r.text, spans) == r.fields())
                cases.append((score, r.ready, exact))
            prepared[name] = cases
        yield proposal_trial(prepared, cfg)


def select(dev, xs):
    groups = layered(dev)
    recipe = json.loads(v11_model.RECIPE.read_bytes())["hybrid11"]
    ready = recipe["ready"]
    if ready["aux"]:
        raise ValueError("Unexpected V11 proposal mixture")
    expanded = dict(prior=ready["prior"], weight=ready["checker"], checker="old", cutoff=ready["cutoff"])
    recipes = dict(expanded12=dict(recipe, ready=expanded))
    histories = {}
    for arm in ("verified12", "hybrid12"):
        trials = sorted(ready_trials(groups, xs, recipe["event"], arm == "hybrid12"), key=lambda t: t["rank"])
        histories[arm] = trials
        recipes[arm] = dict(recipe, ready=trials[0]["config"])
        print(arm, trials[0], flush=True)
    cfg = recipes["verified12"]["ready"]
    recipes["control12"] = dict(recipe, ready=dict(cfg, checker="control"))
    return recipes, histories


def run(source, check):
    dev = data.development()
    rows = sum(dev.values(), [])
    with TemporaryDirectory() as tmp:
        binary = Path(tmp) / "net"
        previous = v11_train.inputs(dev, source, binary)
        net.compile_net(binary)
        logits = net.predict(binary, rows)
        base = v11_model.infer(rows, logits, previous)
        xs = model.infer(rows, logits, base, previous)
    recipes, histories = select(dev, xs)
    publish(model.RECIPE, results(recipes), check)
    publish(REPORT, results(histories), check)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    run(args.source, args.check)
