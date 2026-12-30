"""Select joint proposal, checker and hybrid operating points on development only."""
import argparse
from itertools import product
from pathlib import Path
from tempfile import TemporaryDirectory

from dataset import LABELS
from train import RESULTS, publish, results
import v7_data
from v7_model import values
import v7_train
import v8_model
from v8_train import proposal_trial
import v9_model
import v9_network
from v9_train import intent_trials, event_trials
import v10_model
import v10_network
from v10_train import field_trials
import v11_data as data
import v11_model as model
import v11_network as net

REPORT = RESULTS / "v11_validation.json"


def ready_trials(groups, xs, event_cfg, arm):
    priors = (.15, .3, .45, .6) if arm == "hybrid11" else (0.,)
    verifiers = (.1, .2, .3, .4, .5) if arm != "joint11" else (0.,)
    for aux, prior, checker in product((0., .2, .4, .6), priors, verifiers):
        cfg = dict(aux=aux, prior=prior, checker=checker)
        prepared = {}
        for name, rows in groups.items():
            data = []
            for r in rows:
                x = xs[r.id]
                detected = model.event_score(x, event_cfg) >= event_cfg["cutoff"]
                score, spans = model.choose(x, cfg) if detected else (0., None)
                exact = bool(r.ready and spans and values(r.text, spans) == r.fields())
                data.append((score, r.ready, exact))
            prepared[name] = data
        yield proposal_trial(prepared, cfg)


def select(dev, xs):
    dev = dict(dev)
    dev["publicDevelopment"] = sum((dev.pop("publicDev"+str(k)) for k in (9, 10, 11)), [])
    full = ("layeredDev", "dev7", "dev8", "publicDevelopment")
    marked = v7_data.labeled(sum((g for k, g in dev.items() if k not in full[1:]), []),
                             "development_offsets.csv")
    earlier = {r.id: r for r in marked}
    layered = {name: [earlier.get(r.id, r) for r in dev[name]] for name in full}
    positives = dict(previous=[r for r in marked if r.ready is None])
    positives.update({name: [r for r in rows if r.event] for name, rows in layered.items()})

    def order(trials):
        return sorted(trials, key=lambda t: t["rank"])

    recipes, histories = {}, {}
    for hybrid in (False, True):
        base = dict(intent=order(intent_trials(dev, xs, hybrid)),
                    event=order(event_trials(layered, xs, hybrid)),
                    fields=order(field_trials(positives, xs, hybrid)))
        chosen = {k: t[0]["config"] for k, t in base.items()}
        for arm in (("hybrid11",) if hybrid else ("joint11", "verified11")):
            ready = order(ready_trials(layered, xs, chosen["event"], arm))
            histories[arm] = dict(base, ready=ready)
            recipes[arm] = dict(chosen, ready=ready[0]["config"], labels=LABELS)
            print(arm, recipes[arm], flush=True)
            print(ready[0]["bySet"], flush=True)
    return recipes, histories


def inputs(dev, source, binary):
    rows = sum(dev.values(), [])
    previous = v8_model.infer(rows, v7_train.inputs(dev, source))
    v9_network.compile_net(binary)
    previous = v9_model.infer(rows, v9_network.predict(binary, rows), previous)
    v10_network.compile_net(binary)
    return v10_model.infer(rows, v10_network.predict(binary, rows), previous)


def run(source, check):
    dev = data.development()
    rows = sum(dev.values(), [])
    with TemporaryDirectory() as tmp:
        binary = Path(tmp) / "net"
        previous = inputs(dev, source, binary)
        net.compile_net(binary)
        xs = model.infer(rows, net.predict(binary, rows), previous)
    recipes, histories = select(dev, xs)
    publish(model.RECIPE, results(recipes), check)
    publish(REPORT, results(histories), check)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    run(args.source, args.check)
