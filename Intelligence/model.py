"""CPU-only intent classifiers. All export the same sparse linear score format."""
from collections import Counter
from math import exp, log, sqrt
import random
import re
import unicodedata

from context_features import add_context
from dataset import LABELS

CLASSES = range(len(LABELS))
DESIGNS = {"bayes": "words", "linear": "words", "subword": "mixed"}
VERSION = 1


def tokens(text):
    chars = unicodedata.normalize("NFC", text).lower().replace("’", "'")
    # Preserve letters in item names. Treat numbers as spans, independently
    # of their interpretation by the ledger's currency and locale rules.
    return ["#" if t[0].isdecimal() else t
            for t in re.findall(r"[^\W\d_]+(?:'[^\W\d_]+)*|\d+(?:[.,]\d+)*|\?", chars)]


def features(text, mode, common=None):
    words = tokens(text)
    seq = ["^", *words, "$"]
    f = {"w:" + word: 1.0 for word in words}
    for a, b in zip(seq, seq[1:]):
        f["b:" + a + " " + b] = 1.0
    if mode == "mixed":
        for distance in (2, 3):
            for a, b in zip(seq, seq[distance:]):
                f[f"s{distance}:" + a + " " + b] = 0.5
        for token in words:
            padded = "^" + token + "$"
            for i in range(len(padded)-2):
                f["c:" + padded[i:i+3]] = 0.35
        f["length:" + str(min(len(words), 6))] = 0.5
        f["numbers:" + str(min(words.count("#"), 3))] = 0.5
    if common:
        add_context(f, words, text, common)
    return f


def probabilities(logits):
    largest = max(logits)
    terms = [exp(value - largest) for value in logits]
    total = sum(terms)
    return [x / total for x in terms]


def scores(model, text):
    vector = model["bias"].copy()
    for feature, value in sorted(features(text, model["features"], model.get("common")).items()):
        weights = model["weights"].get(feature)
        if weights:
            for k in CLASSES:
                vector[k] += value * weights[k]
    return probabilities(vector)


def fit_bayes(examples, width):
    # Laplace smoothing, one count per distinct feature per message.
    counts = [Counter() for _ in CLASSES]
    totals = Counter()
    for x, y in examples:
        counts[y].update(i for i, _ in x)
        totals[y] += 1
    normalizers = [log(sum(c.values()) + width) for c in counts]
    weights = [[log(counts[k][i] + 1) - normalizers[k] for k in CLASSES] for i in range(width)]
    return [log(totals[k] / len(examples)) for k in CLASSES], weights


def fit_softmax(examples, width):
    # Multiclass cross-entropy, sparse mini-batches of one, decaying rate.
    rng = random.Random(813)
    bias = [0.0] * len(LABELS)
    weights = [bias.copy() for _ in range(width)]
    for epoch in range(9):
        rng.shuffle(examples)
        rate = 0.13 / sqrt(1 + epoch)
        for x, y in examples:
            logits = bias.copy()
            for i, value in x:
                w = weights[i]
                for k in CLASSES:
                    logits[k] += value * w[k]
            grad = probabilities(logits)
            grad[y] -= 1.0
            for k in CLASSES:
                bias[k] -= rate * grad[k]
            for i, value in x:
                w = weights[i]
                step = rate * value
                for k in CLASSES:
                    w[k] -= step * grad[k]
    return bias, weights


def fit(rows, design):
    mode = DESIGNS[design]
    data = [(features(row.text, mode), LABELS.index(row.label)) for row in rows]
    counts = Counter(key for x, _ in data for key in x)
    # Prune singleton fragments from accidental slot combinations.
    names = sorted(key for key, n in counts.items() if n >= 2)
    index = {name: i for i, name in enumerate(names)}
    examples = [([(index[key], v) for key, v in sorted(x.items()) if key in index], y)
                for x, y in data]
    learn = fit_bayes if design == "bayes" else fit_softmax
    bias, matrix = learn(examples, len(names))

    def rounded(vector):
        return [round(w, 7) for w in vector]

    return dict(version=VERSION, labels=list(LABELS), design=design, features=mode,
                bias=rounded(bias), weights={key: rounded(w) for key, w in zip(names, matrix)})


def decision(vector, cutoff):
    winner = max(CLASSES, key=vector.__getitem__)
    threshold = cutoff if winner == 0 else 0.5
    return LABELS[winner] if vector[winner] >= threshold else "abstain"
