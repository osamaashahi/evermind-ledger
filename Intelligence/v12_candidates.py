"""Grounded single-payment hypotheses, before the V12 verifier looks at any of them."""
from dataclasses import dataclass, replace
from math import log
import unicodedata

from model import probabilities
from v7_data import FIELDS
from v7_spans import tokenize
from v9_guard import safe_amount
import v10_model
from v11_model import compact, joint

LIMIT = 32


def supported(text):
    """A spaced list separator may be adjacent to the price phrase.

    Preserve the original numeric literal and rerun the entire V9 check.
    Never strip a leading minus, attached sign or arithmetic minus symbol.
    """
    if safe_amount(text):
        return True
    for i, c in enumerate(text):
        if c not in "-–—" or not (0 < i < len(text)-1 and text[i-1].isspace() and text[i+1].isspace()):
            continue
        a, b = text[:i].rstrip()[-1:], text[i+1:].lstrip()[:1]
        if not a or not b:
            continue
        if ((a.isalpha() and (b.isdecimal() or unicodedata.category(b) == "Sc"))
                or (a.isdecimal() and b.isalpha())) and safe_amount(text[:i]+" "+text[i+1:]):
            return True
    return False


@dataclass
class Pair:
    i: int
    j: int
    item: tuple
    paid: tuple
    joint: float
    pointer: float
    auxiliary: float


@dataclass
class Slate:
    words: list
    event: float
    eligible: dict
    alternatives: list


def shortlist(tokens, pairs):
    # V11 permits only word endings. Offer a balanced alternative when an
    # otherwise valid noun phrase ends inside a parenthetical qualifier.
    result = pairs[:LIMIT]
    closes = {")": "(", "]": "[", "}": "{"}
    additions = []
    for pair in result:
        k = pair.j+1
        if k >= len(tokens) or tokens[k][0] not in closes:
            continue
        close = tokens[k][0]
        span = [t[0] for t in tokens[pair.i:k]]
        if span.count(closes[close]) == span.count(close)+1:
            additions.append(replace(pair, j=k, item=(pair.item[0], tokens[k][2])))
    # Retain the original five for the fixed-settings comparison.
    return result[:max(5, LIMIT-len(additions))]+additions[:LIMIT-5]


def make(text, z):
    if not supported(text):
        return None
    tokens = tokenize(text)
    words = [w for w, _, _ in tokens]
    pos = words.index("#num")
    price = tokens[pos][1:]
    roles, choices = v10_model.decode(tokens, compact(z), dict.fromkeys(FIELDS))
    none, review, alternatives = joint(tokens, z)
    if not alternatives:
        return None
    item = {s: p for s, p, _ in choices["item"]}
    paid = next(p for s, p, _ in choices["paid"] if s == price)
    ready, clear = probabilities(z[12:14])[1], probabilities(z[14:21])[0]
    personal = roles[price]["paid"]
    evidence = (ready+clear+personal+paid)/4
    pairs = []
    for (i, j), p in alternatives.items():
        span = (tokens[i][1], tokens[j][2])
        pairs.append(Pair(i, j, span, price, p, item[span], item[span]*evidence))
    pairs.sort(key=lambda c: (c.joint+c.auxiliary, c.i, c.j), reverse=True)
    event = .65*probabilities(z[10:12])[1]+.35*(1-none)
    # OOF training can use only the neural outputs. No V9/V10 votes or V11
    # checker features here, as they would have seen the training messages.
    scores = dict(event=event, ready=ready, clear=clear, personal=personal, paid=paid,
                  bill=roles[price]["bill"], none=none, review=review,
                  called=probabilities(z[:10])[0], mass=sum(alternatives.values()),
                  best=max(alternatives.values()), strongest=max(c.pointer for c in pairs))
    return Slate(words, event, scores, shortlist(tokens, pairs))


def clipped(p):
    return max(-1., min(1., log(max(1e-8, p)/max(1e-8, 1-p))/6))


def gate_features(s):
    words, p = s.words, s.words.index("#num")
    f = {"bias": 1., "len:"+str(min(16, len(words))): .35}
    for name, value in s.eligible.items():
        f["@"+name] = 2*value-1
        f["!"+name] = clipped(value)
    seq = ["^", *words, "$"]
    for k, word in enumerate(seq):
        f["w:"+word] = .45
        f[("l:" if k <= p else "r:")+word] = .35
        if abs(k-1-p) <= 3:
            f["n"+str(k-1-p)+":"+word] = .38
        if k:
            f["pair:"+seq[k-1]+" "+word] = .38
        for t in range(len(word)-2):
            f["ch:"+word[t:t+3]] = .16
    return f


def span_features(s, c, rank):
    words, i, j = s.words, c.i, c.j
    p = words.index("#num")
    left = words[i-1] if i else "^"
    right = words[j+1] if j+1 < len(words) else "$"
    f = {"@pointer": c.pointer, "@joint": c.joint,
         "!pointer": clipped(c.pointer), "!joint": clipped(c.joint),
         "order:"+str(min(rank, 5)): .55, "length:"+str(min(j-i, 6)): .65,
         "gap:"+str(max(-6, min(6, p-(i if p<i else j)))): .55,
         "left:"+left: .8, "right:"+right: .8, "around:"+left+" "+right: .7,
         "start:"+words[i]: .6, "end:"+words[j]: .6}
    for k in range(i, j+1):
        f["in:"+words[k]] = .6
        f["suffix:"+words[k][-3:]] = .22
    for side, k in (("l", i-2), ("r", j+2)):
        if 0 <= k < len(words):
            f[side+":"+words[k]] = .45
    return f
