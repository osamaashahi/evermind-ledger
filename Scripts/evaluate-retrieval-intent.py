#!/usr/bin/env python3
"""Test retrieval intent classification on synthetic chat dialogues.

The default is the original 5-fold development experiment. --locked trains a
challenger on the four regression sets and measures the separate final set.

Only the operation (e.g. count vs total) is scored. This experiment cannot
select items, resolve dates, compute amounts or authorize any ledger action.
No learned parameters are saved. Run with python3 -BS from any directory.
"""

import argparse
import math
import random
import re
from collections import Counter, defaultdict
from pathlib import Path

ASSETS = Path(__file__).resolve().parents[1] / "EvermindTests/IntentResearch/Assets"
FOLDS = 5
SEED = 196


def dialogues(name="Development"):
    data = ASSETS / f"Retrieval{name}.tsv"
    groups = defaultdict(list)
    for line in data.read_text(encoding="utf-8").splitlines():
        group, utterance, intent, _, _, _, _ = line.split("\t")
        groups[group].append((utterance, intent))
    result = list(groups.values())
    random.Random(SEED).shuffle(result)
    return result


def features(text, previous):
    """Binary n-grams normalized per view. No IDs, expected scopes or past labels."""
    for prefix, sentence, scale in [("now", text, 1.0), ("prev", previous, 0.55)]:
        if not sentence:
            continue
        words = re.findall(r"\w+|[^\w\s]", sentence.casefold().replace("’", "'"))
        tokens = ["^", *words, "$"]
        lexical = set(words) | {" ".join(pair) for pair in zip(tokens, tokens[1:])}
        chars = " ".join(tokens)
        grams = {chars[i:i+n] for n in (3, 4) for i in range(len(chars) - n + 1)}
        for view, terms in [("word", lexical), ("char", grams)]:
            weight = scale / math.sqrt(len(terms))
            for term in sorted(terms):
                yield (prefix, view, term), weight


def examples(group, use_context):
    for i, (text, label) in enumerate(group):
        previous = group[i-1][0] if use_context and i else None
        yield list(features(text, previous)), label, i == 0


def logits(weights, vector):
    return [sum(row.get(feature, 0.0) * value for feature, value in vector)
            for row in weights]


def fit(train, seed):
    """Multinomial logistic regression with sparse SGD and class balancing."""
    frequency = Counter(label for _, label, _ in train)
    classes = sorted(frequency)
    weights = [defaultdict(float) for _ in classes]
    rng = random.Random(seed)
    for epoch in range(18):
        rng.shuffle(train)
        for vector, target, _ in train:
            scores = logits(weights, vector)
            peak = max(scores)
            exps = [math.exp(score - peak) for score in scores]
            z = sum(exps)
            balance = math.sqrt(len(train) / (len(classes) * frequency[target]))
            rate = 0.6 * balance / math.sqrt(epoch + 1)
            for label, row, probability in zip(classes, weights, exps):
                delta = rate * ((target == label) - probability / z)
                for key, value in vector:
                    row[key] += delta * value
    return classes, weights


def fraction(a, b):
    return f"{a}/{b} ({a / b:.1%})" if b else "undefined (0/0)"


def report(rows):
    for name, group in [("all", rows), ("initial", [r for r in rows if r[2]]),
                        ("subsequent", [r for r in rows if not r[2]])]:
        correct = sum(y == p for y, p, _ in group)
        print(f"  {name} intent accuracy {fraction(correct, len(group))}")
    needed = sum(y == "clarify" for y, _, _ in rows)
    proposed = sum(p == "clarify" for _, p, _ in rows)
    caught = sum(y == p == "clarify" for y, p, _ in rows)
    print(f"  clarify precision {fraction(caught, proposed)}, recall {fraction(caught, needed)}")


def locked():
    # Use the original hyperparameters and contextual features unchanged.
    train = [example for name in ("Development", "Holdout", "Fresh", "Unfamiliar")
             for group in dialogues(name) for example in examples(group, True)]
    classes, weights = fit(train, SEED)
    predictions = []
    for group in dialogues("Locked"):
        for vector, target, initial in examples(group, True):
            scores = logits(weights, vector)
            predictions.append((target, classes[scores.index(max(scores))], initial))
    print(f"Contextual classifier, {len(train)} training turns, {len(predictions)} locked turns")
    report(predictions)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--locked", action="store_true",
                        help="Train on the four regression sets, score on the independent final set.")
    if parser.parse_args().locked:
        locked()
        return
    groups = dialogues()
    print(f"Development only, {len(groups)} dialogues, {FOLDS} folds by dialogue, seed {SEED}")
    for context in (False, True):
        samples = [list(examples(group, context)) for group in groups]
        results = []
        for fold in range(FOLDS):
            train, validation = [], []
            for i, group in enumerate(samples):
                (validation if i % FOLDS == fold else train).extend(group)
            classes, weights = fit(train, SEED + fold)
            for vector, target, initial in validation:
                scores = logits(weights, vector)
                prediction = classes[scores.index(max(scores))]
                results.append((target, prediction, initial))
        print("Current + previous utterance" if context else "Current utterance only")
        report(results)


if __name__ == "__main__":
    main()
