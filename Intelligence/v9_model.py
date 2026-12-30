"""Contextual neural decoding. Choose exact source spans, or leave the fields empty."""
from dataclasses import dataclass
import json

from model import probabilities
import v6_model
from v6_train import blend
from v7_data import FIELDS
from v7_fit import CLASSES
from v7_model import reason
from v7_spans import tokenize
import v8_model
from v9_data import V9
from v9_guard import safe_amount
from v9_network import MAX_ITEM, kind

RECIPE = V9 / "recipe.json"
CHECK = V9 / "check.json"


@dataclass
class Input:
    labels: list
    event: float
    ready: float
    reason: dict
    options: dict
    single: bool
    prior: list
    reported: float
    eligible: float
    verified: float


def candidates(tokens, logits):
    # Same legal intervals, scoring and null class as the training loss.
    yield "item", None, logits[21]
    yield "paid", None, logits[22]
    yield "bill", None, logits[23]
    for i, (w, start, end) in enumerate(tokens):
        base = 24 + 5*i
        if kind(w) == 2:
            yield "paid", (start, end), logits[base+3]
            yield "bill", (start, end), logits[base+4]
        if kind(w) != 1:
            continue
        inside = 0.
        for j in range(i, min(len(tokens), i+MAX_ITEM)):
            token, _, stop = tokens[j]
            if kind(token) >= 2:
                break
            inside += logits[24+5*j+2]
            if kind(token) == 1:
                yield "item", (start, stop), logits[base]+logits[24+5*j+1]+.5*inside


def options(text, logits, prior):
    choices = {k: {} for k in FIELDS}
    for k, span, score in candidates(tokenize(text), logits):
        choices[k][span] = score
    out = {}
    for k, scores in choices.items():
        s = prior[k]
        target = (s["start"], s["end"]) if s else None
        p = probabilities(list(scores.values()))
        out[k] = [(span, prob, int(span == target)) for span, prob in zip(scores, p, strict=True)]
    return out


def verifier(check, text):
    feats = v6_model.features(text, check["common"])
    return v6_model.sigmoid(sum(check["weights"][k][0]*v for k, v in sorted(feats.items())
                                if k in check["weights"]))


def infer(rows, raw, previous, extra=True):
    recipe = json.loads(v8_model.RECIPE.read_bytes())
    check = json.loads((CHECK if extra else CHECK.with_name("control_check.json")).read_bytes())
    out = {}
    for r in rows:
        z = raw[r.id]
        old = previous[r.id]
        spans = v8_model.fields(old, recipe["fields"])
        out[r.id] = Input(probabilities(z[:10]), probabilities(z[10:12])[1], probabilities(z[12:14])[1],
                          dict(zip(CLASSES, probabilities(z[14:21]), strict=True)), options(r.text, z, spans),
                          safe_amount(r.text), v8_model.intent(old, recipe["intent"]),
                          v8_model.event_score(old, recipe["event"]), old.outcomes[2], verifier(check, r.text))
    return out


def intent(x, cfg):
    return blend([x.labels, x.prior], cfg)


def event_score(x, cfg):
    return (1-cfg["prior"])*x.event + cfg["prior"]*x.reported


def fields(x, cfg):
    def best(k, count):
        prior = cfg["item" if k == "item" else "amount"]
        ranked = [(span, (1-prior)*p + prior*vote) for span, p, vote in x.options[k]]
        return sorted(ranked, key=lambda pair: -pair[1])[:count]

    # If two roles prefer the same number, the optimum uses at most one
    # runner-up. Null is always compatible with both roles.
    paid, bill = max(((a, b) for a in best("paid", 2) for b in best("bill", 2)
                      if not a[0] or a[0] != b[0]), key=lambda pair: pair[0][1]*pair[1][1])
    selected = (best("item", 1)[0], paid, bill)
    return {k: dict(start=s[0], end=s[1], score=p) if s else None
            for k, (s, p) in zip(FIELDS, selected, strict=True)}


def eligibility(x, spans, cfg):
    if not (x.single and spans["item"] and spans["paid"] and not spans["bill"]):
        return 0.
    values = (x.ready, x.reason["clear"], x.eligible, x.verified)
    score = sum(v*w for v, w in zip(values, cfg["weights"], strict=True))
    certainty = min(spans[k]["score"] for k in ("item", "paid"))
    return score * (1 - cfg["confidence"]*(1-certainty))


def classify(x, recipe, chosen=None):
    vector = intent(x, recipe["intent"])
    score = event_score(x, recipe["event"])
    event = score >= recipe["event"]["cutoff"]
    if chosen is None:
        chosen = fields(x, recipe["fields"])
    selected = chosen if event else dict.fromkeys(FIELDS)
    value = eligibility(x, selected, recipe["ready"]) if event else 0.
    ready = value >= recipe["ready"]["cutoff"]
    return vector, dict(event=event, eventScore=score, ready=ready, readyScore=value, spans=selected,
                        reason=reason(x, event, selected, ready))
