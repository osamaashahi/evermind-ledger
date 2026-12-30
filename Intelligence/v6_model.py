"""Sparse ten-intent model and independent payment and evidence classifiers."""
from collections import Counter
from math import exp, log, sqrt
import random
import re
import unicodedata

from dataset import LABELS
from model import probabilities
from v5_specialist import features as basic, tokenize
from v6_data import V6, family

MODEL = V6 / "heads.json"
NB = V6 / "multiview.json"
RECIPE = V6 / "recipe.json"
INTENTS = range(len(LABELS))
EVENT, READY = len(LABELS), len(LABELS) + 1
WIDTH = READY + 1
NUMBERS = re.compile(r"\d+(?:[.,]\d+)*")


def single_number(text):
    """A shape necessary for the simple verification path, never an amount parser."""
    clean = unicodedata.normalize("NFKC", text)
    match = list(NUMBERS.finditer(clean))
    if len(match) != 1 or not any(c.isalpha() for c in clean):
        return False
    i, j = match[0].span()
    return (not clean[:i].rstrip().endswith(("-", "−", "+", "/", "⁄"))
            and not clean[j:].lstrip().startswith(("%", "‰", "/", "⁄")))


def features(text, common):
    raw = tokenize(text)
    f = basic(raw, common)
    words = [t.lower() for t in raw]
    count = min(3, words.count("#"))
    f["digits:" + str(count)] = .85
    f["number:" + str(int(single_number(text)))] = 1.
    f["span:" + str(count) + ":" + str(min(12, len(words)))] = .6
    # Represent both lexical evidence and its position relative to amount spans.
    before = 0
    seen = []
    for i, word in enumerate(words):
        if word == "#":
            before += 1
            continue
        if word in common:
            side = str(min(2, before)) + str(min(2, count - min(before, count)))
            f["side:" + side + word] = .55
            for previous in seen[-5:]:
                f["order:" + previous + " " + word] = .4
            seen.append(word)
        if len(word) >= 3:
            padded = "^" + word + "$"
            for j in range(len(word)):
                f["c:" + padded[j:j+3]] = .31
        if word[:1].isalpha():
            for distance in (1, 2):
                if i >= distance and words[i-distance] == "#":
                    f["after" + str(distance) + ":" + word] = .42
                if i+distance < len(words) and words[i+distance] == "#":
                    f["before" + str(distance) + ":" + word] = .42
    return f


def sigmoid(score):
    return 1 / (1 + exp(max(-60., min(60., -score))))


def encode(rows):
    # Count families once when inducing a vocabulary of frequent context words.
    support = Counter()
    used = set()
    for r in rows:
        key = family(r)
        if key not in used:
            support.update({t.lower() for t in tokenize(r.text)})
            used.add(key)
    common = {k: True for k, n in sorted(support.items()) if n >= 14}
    inputs = [features(r.text, common) for r in rows]
    counts = Counter(k for f in inputs for k in f)
    keys = sorted(k for k, n in counts.items() if n >= 2)
    index = {k: i for i, k in enumerate(keys)}
    encoded = [[(index[k], value) for k, value in sorted(f.items()) if k in index] for f in inputs]
    return common, keys, encoded


def fit(rows, seed=619):
    common, keys, inputs = encode(rows)
    # Independent losses. Missing readiness annotations never become negative labels.
    targets = [(LABELS.index(r.label), r.event, r.ready) for r in rows]
    # A context-rich training row should not count as little as one slot substitution.
    singleton = [i for i, r in enumerate(rows) if "-" not in r.id]
    variants = [i for i, r in enumerate(rows) if "-" in r.id]
    weights = [[0.]*WIDTH for _ in keys]
    sums = [[0.]*WIDTH for _ in keys]
    rng = random.Random(seed)
    dims = range(WIDTH)
    for epoch in range(10):
        order = singleton + [i for i in variants if (epoch + i) % 3 == 0]
        rng.shuffle(order)
        for i in order:
            active = [(j, value) for j, value in inputs[i] if rng.random() >= .19]
            logits = [0.]*WIDTH
            for j, value in active:
                w = weights[j]
                for c in dims:
                    logits[c] += value * w[c]
            label, event, ready = targets[i]
            grad = probabilities(logits[:EVENT])
            grad[label] -= 1
            grad.append(sigmoid(logits[EVENT]) - event)
            # Learn readiness conditional on expense evidence. Retain a smaller
            # sample weight for non-events, which are already gated upstream.
            grad.append(0. if ready is None else (1 if event else .20) * (sigmoid(logits[READY]) - ready))
            rate = .22 / sqrt(epoch + 1) * min(1., 29 / (1 + sum(x*x for _, x in active)))
            for j, value in active:
                w = weights[j]
                step = rate * value
                for c in dims:
                    w[c] -= step * grad[c]
        if epoch >= 5:
            for target, source in zip(sums, weights, strict=True):
                for c in dims:
                    target[c] += .2 * source[c]
    return dict(labels=LABELS, common=common, weights={
        k: [round(v, 7) for v in w] for k, w in zip(keys, sums, strict=True)})


def predict(model, text):
    logits = [0.]*WIDTH
    for key, x in sorted(features(text, model["common"]).items()):
        w = model["weights"].get(key)
        if w:
            for c in range(WIDTH):
                logits[c] += x * w[c]
    return probabilities(logits[:EVENT]), sigmoid(logits[EVENT]), sigmoid(logits[READY])
