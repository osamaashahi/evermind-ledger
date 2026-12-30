"""Independent message-level checks for payer, completion and readiness."""
import argparse
from collections import Counter
from math import sqrt
from random import Random

from dataset import LABELS
from model import probabilities
from train import packed, publish
import v6_model
import v6_data
import v6b
import v7_data
import v7_fit
from v8_data import V8, fresh

VERIFY = V8 / "verifier.json"
REASONS = V8 / "reasons.json"
N = len(LABELS)
WIDTH = N + 3


def fit():
    # The two V6B sides deliberately emphasize eligibility. Some incomplete
    # examples were given placeholder purchase labels, so mask their intent loss.
    initial = v6_data.training()
    pairs = v6b.pairs()
    newer = [r for name in v7_data.TRAIN for r in v7_data.load(name)] + fresh()
    rows = initial + pairs + newer
    targets = [(None if len(initial) <= i < len(initial)+len(pairs) else LABELS.index(r.label),
                r.event, r.ready) for i, r in enumerate(rows)]
    print("Fitting verifier on", len(rows), Counter(t[1:] for t in targets), flush=True)
    common, keys, features = v6_model.encode(rows)
    rng = Random(812)
    dims = range(WIDTH)
    weights = [[0.] * WIDTH for _ in keys]
    average = [[0.] * WIDTH for _ in keys]
    unique = [i for i, r in enumerate(rows) if "-" not in r.id]
    variants = [i for i, r in enumerate(rows) if "-" in r.id]
    for epoch in range(11):
        order = unique + [i for i in variants if (epoch+i) % 3 == 0]
        rng.shuffle(order)
        for i in order:
            active = [(k, v) for k, v in features[i] if rng.random() >= .22]
            logits = [0.]*WIDTH
            for k, v in active:
                w = weights[k]
                for j in dims:
                    logits[j] += w[j]*v
            label, event, ready = targets[i]
            grad = [0.]*N
            if label is not None:
                grad = probabilities(logits[:N])
                grad[label] -= 1.
            check = probabilities(logits[N:])
            if ready is None:
                # Supervise the marginal likelihood of a reported expense. No
                # assumption about readiness for examples lacking that annotation.
                if not event:
                    raise ValueError("Expected partial supervision on payments only")
                a, b = probabilities(logits[N+1:])
                check[1] -= a
                check[2] -= b
            else:
                check[event + ready] -= 1.
            grad.extend(check)
            rate = .22 / sqrt(epoch+1) * min(1., 30/(1+sum(v*v for _, v in active)))
            for k, v in active:
                w = weights[k]
                step = rate*v
                for j in dims:
                    w[j] -= step*grad[j]
        if epoch >= 6:
            for a, w in zip(average, weights, strict=True):
                for j in dims:
                    a[j] += .2*w[j]
    return dict(labels=LABELS, outcomes=("none", "review", "eligible"), rows=len(rows),
                common=common, weights={k: [round(v, 7) for v in w]
                                       for k, w in zip(keys, average, strict=True)})


def predict(model, text):
    logits = [0.]*WIDTH
    for k, value in sorted(v6_model.features(text, model["common"]).items()):
        if w := model["weights"].get(k):
            for j in range(WIDTH):
                logits[j] += w[j]*value
    return probabilities(logits[:N]), probabilities(logits[N:])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("part", choices=("verifier", "reasons"))
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    if args.part == "verifier":
        publish(VERIFY, packed(fit()) + "\n", args.check)
    else:
        rows = [r for name in v7_data.TRAIN for r in v7_data.load(name)] + fresh()
        publish(REASONS, packed(v7_fit.fit_reasons(rows)) + "\n", args.check)
