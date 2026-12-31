"""Sparse, deterministic Q5 rerankers. Input is training-only Swift features."""

import json
from math import exp, sqrt
from pathlib import Path
from random import Random


# Prior and step sizes are in each loss's own score units.
DEFAULTS = {"perceptron": (0.30, 1.0), "softmax": (1.50, 0.15),
            "margin": (0.65, 0.10), "experts": (0.65, 0.10)}


def configs(round_index: int, previous: dict | None, seed: int) -> list[dict]:
    """Search around the incumbent's relative trust in the guarded default."""
    incumbent = previous or {}
    trust = incumbent.get("trust", 1.0)
    winner = incumbent.get("name")
    result = []
    others = iter((-1, 1, 0, 0))
    for name, (prior, step) in DEFAULTS.items():
        # Reverse two perturbations each round and keep the third challenger at the incumbent scale.
        direction = 0 if name == winner else next(others)
        if round_index % 2 == 0:
            direction *= -1
        spread = 0.6 / sqrt(round_index) if round_index else 0
        scale = round(min(2.5, max(0.25, trust * (1 + spread * direction))), 6)
        result.append(dict(name=name, prior=round(prior * scale, 6), trust=scale, step=step,
                           epochs=6, seed=seed + round_index))
        if name == "softmax":
            result[-1]["decay"] = 0.05
    return result


def _gate(features):
    """Route the entire turn, including the default, before removing common terms."""
    if any("role.pending" in v for v in features):
        return "pending/"
    if any("role.paired" in v for v in features):
        return "paired/"
    return "plain/"


def _examples(paths, stats, experts):
    groups = {}
    for path in paths:
        with Path(path).open(encoding="utf-8") as stream:
            for line, row in enumerate(stream, 1):
                record = json.loads(row)
                gold, features = record["gold"], record["features"]
                if (type(gold) is not int or not isinstance(features, list) or not features
                        or not -1 <= gold < len(features)
                        or any(not isinstance(v, list) or not all(isinstance(k, str) and k for k in v)
                               or len(v) != len(set(v)) for v in features)):
                    raise ValueError(f"Invalid candidates in {path}, line {line}")
                stats["turns"] += 1
                if gold < 0:
                    stats["missing"] += 1
                elif len(features) == 1:
                    stats["forced"] += 1
                else:
                    prefix = _gate(features) if experts else ""
                    vocab, examples = groups.setdefault(prefix, ({}, []))
                    # Shared terms cancel in every ranking objective.
                    common = set(features[0]).intersection(*features[1:])
                    choices = [[vocab.setdefault(k, len(vocab)) for k in v if k not in common]
                               for v in features]
                    examples.append((gold, choices))
    if not groups:
        raise ValueError("No rankable training turns")
    stats.update(trained=sum(len(x) for _, x in groups.values()),
                 features=sum(len(v) for v, _ in groups.values()))
    return groups


def _contrast(gold, rival):
    """Difference of two sparse binary vectors with common terms removed."""
    diff = dict.fromkeys(gold, 1)
    for i in rival:
        if i in diff:
            del diff[i]
        else:
            diff[i] = -1
    return diff


def _fit_ranker(vocab, examples, config, stats):
    """Give each ranker its own shuffle, weight vector and averaging clock."""
    name, prior, step = config["name"], config["prior"], config["step"]
    rng = Random(config["seed"])
    weights = [0.0] * len(vocab)
    squares = [0.0] * len(vocab)
    averaged = [0.0] * len(vocab)
    duration = len(examples) * config["epochs"]
    t = 0
    for epoch in range(config["epochs"]):
        if name == "softmax" and epoch:
            weights = [v * (1 - config["decay"]) for v in weights]
        rng.shuffle(examples)
        for gold, choices in examples:
            scores = [sum(weights[i] for i in v) for v in choices]
            scores[0] += prior
            t += 1
            if name == "softmax":
                top = max(scores)
                probs = [exp(x - top) for x in scores]
                z = sum(probs)
                gradient = dict.fromkeys(choices[gold], 1.0)
                for p, v in zip(probs, choices):
                    p /= z
                    for i in v:
                        gradient[i] = gradient.get(i, 0.0) - p
                for i, g in gradient.items():
                    squares[i] += g * g
                    weights[i] += step * g / sqrt(1e-8 + squares[i])
            else:
                if name == "perceptron":
                    rival = max(range(len(scores)), key=scores.__getitem__)
                    if rival == gold:
                        continue
                else:
                    rival = max((j for j in range(len(scores)) if j != gold), key=scores.__getitem__)
                    loss = 1 + scores[rival] - scores[gold]
                    if loss <= 0:
                        continue
                diff = _contrast(choices[gold], choices[rival])
                if not diff:
                    continue
                rate = step / len(diff) if name == "perceptron" else min(step, loss / len(diff))
                for i, direction in diff.items():
                    delta = rate * direction
                    weights[i] += delta
                    # This increment survives in every remaining iterate.
                    averaged[i] += delta * (duration - t + 1)
            stats["updates"] += 1
    if name != "softmax":
        weights = [v / duration for v in averaged]
    return {k: round(weights[i], 10) for k, i in vocab.items() if abs(weights[i]) > 5e-11}


def fit(paths, config, destination):
    """Fit one candidate from scratch, independently of any evaluation data."""
    name, prior, step = config["name"], config["prior"], config["step"]
    if name not in DEFAULTS or config["epochs"] < 1 or step <= 0 or prior < 0:
        raise ValueError("Invalid training configuration")
    stats = dict(turns=0, missing=0, forced=0, updates=0)
    experts = name == "experts"
    groups = _examples(paths, stats, experts)
    sparse = {}
    for prefix, (vocab, examples) in groups.items():
        weights = _fit_ranker(vocab, examples, config, stats)
        sparse.update((prefix + key, value) for key, value in weights.items())
    model = dict(format=5, prior=prior, weights=sparse)
    if experts:
        model["experts"] = True
    Path(destination).write_text(json.dumps(model, sort_keys=True, separators=(",", ":"),
                                            allow_nan=False) + "\n", encoding="utf-8")
    return dict(stats, nonzero=len(sparse))
