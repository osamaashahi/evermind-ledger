"""Operating-point selection on labeled development groups only."""
import argparse
from itertools import product
import json
from pathlib import Path
from tempfile import TemporaryDirectory

from train import RESULTS, publish, results
from v7_model import values
from v8_train import proposal_trial
import v11_model
import v11_network as net
import v11_train
import v12_model
import v12_train
import v13_data as data
import v13_model as model

REPORT = RESULTS/"v13_validation.json"


def groups(dev):
    merged = dict(dev)
    merged["publicDev12"] = merged["publicDev12"] + merged.pop("publicDev13")
    return v12_train.layered(merged)


def trials(datasets, xs, event, weights):
    for w, e in product(weights, (0., .25, .5, .75, 1.)):
        cfg = dict(model="full", weight=w, evidence=e, gated=False)
        prepared = {}
        for name, rows in datasets.items():
            data = []
            for r in rows:
                x = xs[r.id]
                score, spans = model.choose(x, cfg, model.event_score(x, event))
                exact = bool(r.ready and spans and values(r.text, spans) == r.fields())
                data.append((score, r.ready, exact))
            prepared[name] = data
        yield proposal_trial(prepared, cfg)


def select(dev, xs):
    datasets = groups(dev)
    recipe = json.loads(v12_model.RECIPE.read_bytes())["hybrid12"]
    recipes, histories = {}, {}
    for arm, weights in (("joint13", (1.,)), ("hybrid13", (.15, .3, .45, .6, .75, .9))):
        history = sorted(trials(datasets, xs, recipe["event"], weights), key=lambda t: t["rank"])
        histories[arm] = history
        recipes[arm] = dict(recipe, ready=history[0]["config"])
        print(arm, history[0], flush=True)
    cfg = recipes["hybrid13"]["ready"]
    recipes["control13"] = dict(recipe, ready=dict(cfg, model="control"))
    recipes["gated13"] = dict(recipe, ready=dict(cfg, gated=True))
    return recipes, histories


def run(source, check):
    dev = data.development()
    rows = sum(dev.values(), [])
    with TemporaryDirectory() as tmp:
        binary = Path(tmp)/"net"
        previous = v11_train.inputs(dev, source, binary)
        net.compile_net(binary)
        raw = net.predict(binary, rows)
        base = v11_model.infer(rows, raw, previous)
        xs = model.infer(rows, raw, v12_model.infer(rows, raw, base, previous))
    recipes, histories = select(dev, xs)
    publish(model.RECIPE, results(recipes), check)
    publish(REPORT, results(histories), check)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    run(args.source, args.check)
