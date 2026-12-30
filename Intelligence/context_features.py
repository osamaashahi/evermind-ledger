"""Train-only vocabulary and value-independent sequence features for V4."""
from collections import Counter
import unicodedata


def vocabulary(rows, tokenize, min_docs=40):
    counts = Counter(w for row in rows for w in set(tokenize(row.text)))
    return {token: True for token in sorted(counts) if counts[token] >= min_docs}


def add_context(features, words, text, common):
    """Share context around rare nouns. No lexical, locale or currency lists."""
    shape = ["^", *(w if w in common else "*" for w in words), "$"]
    for n, strength in ((2, 0.75), (3, 0.80), (4, 0.55)):
        for i in range(len(shape) - n + 1):
            features[f"frame{n}:" + " ".join(shape[i:i+n])] = strength

    # Let the learner distinguish the same expression used with or without
    # a number. Do not treat a number or a currency symbol as proof of payment.
    numeric = "digit" if "#" in words else "plain"
    for i, word in enumerate(words, 1):
        features[f"{numeric}:{word}"] = 0.60
        features[f"before:{shape[i-1]} {word}"] = 0.55
        features[f"after:{word} {shape[i+1]}"] = 0.55
        if i <= 2 or i == len(words):
            features[f"pos{min(i, 3)}:{word}"] = 0.65

    for char in text:
        if unicodedata.category(char) == "Sc":
            features["mark:money"] = 0.75
        elif char in "/?:,;":
            features["mark:" + char] = 0.55
