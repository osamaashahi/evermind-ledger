"""An independent verifier trained only on explicitly annotated single-number examples."""
import argparse
from math import sqrt
from random import Random

from train import packed, publish
import v6_model
import v9_data
from v9_model import CHECK


def fit(extra=True):
    rows = [r for r in v9_data.training(extra) if r.ready is not None and v6_model.single_number(r.text)]
    common, keys, features = v6_model.encode(rows)
    rng = Random(929)
    weights, average = [0.]*len(keys), [0.]*len(keys)
    for epoch in range(15):
        order = [i for i, r in enumerate(rows) if "-" not in r.id or (epoch+i) % 3 == 0]
        rng.shuffle(order)
        for i in order:
            active = [(k, v) for k, v in features[i] if rng.random() >= .18]
            p = v6_model.sigmoid(sum(weights[k]*v for k, v in active))
            grad = (p-rows[i].ready) * (1 if rows[i].ready else 1.5)
            step = .28/sqrt(1+epoch) * min(1., 24/(1+sum(v*v for _, v in active)))
            for k, v in active:
                weights[k] -= grad*step*v
        if epoch >= 10:
            for i, weight in enumerate(weights):
                average[i] += weight/5
    return dict(rows=len(rows), positives=sum(r.ready for r in rows), common=common,
                weights={k: [round(w, 7)] for k, w in zip(keys, average, strict=True)})


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--check", action="store_true")
    parser.add_argument("--control", action="store_true")
    args = parser.parse_args()
    path = CHECK.with_name("control_check.json") if args.control else CHECK
    publish(path, packed(fit(not args.control))+"\n", args.check)
