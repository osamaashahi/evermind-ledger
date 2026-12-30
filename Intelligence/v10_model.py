"""V10 joint selection. Ground each role, price and item in the same message."""
from dataclasses import dataclass
import json

from model import probabilities
from v6_train import blend
from v7_data import FIELDS
from v7_fit import CLASSES
from v7_model import reason
from v7_spans import tokenize
import v9_model as nine
from v10_data import ROLES, V10
from v10_network import MAX_ITEM, kind

RECIPE = V10 / "recipe.json"


@dataclass
class Input:
    labels: list
    event: float
    ready: float
    reason: dict
    options: dict
    roles: dict
    single: bool
    prior: list
    reported: float
    eligible: float


def candidates(tokens, z):
    # Match the loss in V10/network.cpp. A product name must contain a word.
    for field, k in enumerate(FIELDS):
        yield k, None, z[21+field]
    for i, (w, a, b) in enumerate(tokens):
        base = 32+13*i
        if kind(w) == 2:
            yield "paid", (a, b), z[base+3]
            yield "bill", (a, b), z[base+4]
        if kind(w) not in (1, 2):
            continue
        word, inside = False, 0.
        for j in range(i, min(i+MAX_ITEM, len(tokens))):
            token, _, stop = tokens[j]
            if kind(token) == 3:
                break
            word |= kind(token) == 1
            inside += z[32+13*j+2]
            if word and kind(token) in (1, 2):
                yield "item", (a, stop), z[base]+z[32+13*j+1]+.5*inside


def decode(tokens, z, previous):
    roles = {}
    for i, (w, start, end) in enumerate(tokens):
        if kind(w) == 2:
            logits = [z[32+13*i+5+j]+.5*z[24+j] for j in range(len(ROLES))]
            roles[start, end] = dict(zip(ROLES, probabilities(logits), strict=True))
    options = {k: {} for k in FIELDS}
    for k, span, score in candidates(tokens, z):
        options[k][span] = score
    for k, scores in options.items():
        s = previous[k]
        target = (s["start"], s["end"]) if s else None
        options[k] = [(span, p, int(span == target)) for span, p in
                      zip(scores, probabilities(list(scores.values())), strict=True)]
    return roles, options


def infer(rows, raw, previous):
    recipe = json.loads(nine.RECIPE.read_bytes())["v9"]
    out = {}
    for r in rows:
        z, old = raw[r.id], previous[r.id]
        spans = nine.fields(old, recipe["fields"])
        roles, choices = decode(tokenize(r.text), z, spans)
        out[r.id] = Input(probabilities(z[:10]), probabilities(z[10:12])[1], probabilities(z[12:14])[1],
                          dict(zip(CLASSES, probabilities(z[14:21]), strict=True)), choices, roles,
                          old.single, nine.intent(old, recipe["intent"]), nine.event_score(old, recipe["event"]),
                          nine.eligibility(old, spans, recipe["ready"]))
    return out


def intent(x, cfg):
    return blend([x.labels, x.prior], cfg)


def event_score(x, cfg):
    return (1-cfg["prior"])*x.event + cfg["prior"]*x.reported


def monetary(x, cfg):
    def best(k):
        prior = cfg["amount"]
        missing = 1 - max((v[k] for v in x.roles.values()), default=0.)
        # Soft role evidence allows a conflicting pointer to be corrected.
        mass = [(s, ((1-prior)*p+prior*vote)*(.02+(x.roles[s][k] if s else missing))**cfg["role"])
                for s, p, vote in x.options[k]]
        total = sum(p for _, p in mass)
        return sorted([(s, p/total) for s, p in mass], key=lambda pair: -pair[1])[:2]

    return max(((a, b) for a in best("paid") for b in best("bill") if not a[0] or a[0] != b[0]),
               key=lambda pair: pair[0][1]*pair[1][1])


def fields(x, cfg):
    paid, bill = monetary(x, cfg)
    blocked = [s for s, _ in (paid, bill) if s]
    prior = cfg["item"]
    item = max(((s, (1-prior)*p+prior*vote) for s, p, vote in x.options["item"]
                if not s or not any(a < s[1] and b > s[0] for a, b in blocked)), key=lambda pair: pair[1])
    return {k: dict(start=s[0], end=s[1], score=p) if s else None
            for k, (s, p) in zip(FIELDS, (item, paid, bill), strict=True)}


def eligibility(x, spans, cfg):
    paid = spans["paid"]
    if not (x.single and spans["item"] and paid and not spans["bill"]):
        return 0.
    personal = x.roles[paid["start"], paid["end"]]["paid"]
    values = (x.ready, x.reason["clear"], personal, x.eligible)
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
