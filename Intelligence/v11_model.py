"""Decode whole transactions and independently check the top text-grounded alternatives."""
from dataclasses import dataclass
import json

from model import probabilities
from v7_data import FIELDS
from v7_fit import CLASSES
from v7_model import reason
from v7_spans import tokenize
from v9_guard import safe_amount
import v10_model as ten
from v10_model import intent, event_score, fields
from v11_data import V11
from v11_network import GLOBAL, LOCAL
import v11_verify as verifier

RECIPE = V11 / "recipe.json"


@dataclass
class Candidate:
    item: tuple
    paid: tuple
    joint: float
    auxiliary: float
    verified: float
    prior: float


@dataclass
class Input(ten.Input):
    candidates: list


def compact(z):
    # Preserve V10's shared role and conditional pointer decoder.
    return z[:32]+[v for i in range(GLOBAL, len(z), LOCAL) for v in z[i:i+13]]


def joint(tokens, z):
    """Match network.cpp including both alternatives to a proposal."""
    price, = [k for k, (w, _, _) in enumerate(tokens) if w == "#num"]
    p = GLOBAL+LOCAL*price
    scores, spans = list(z[32:34]), []
    for i, j in verifier.intervals(tokens):
        a, b = GLOBAL+LOCAL*i, GLOBAL+LOCAL*j
        inside = sum(z[t+2] for t in range(a, b+1, LOCAL))
        interaction = sum((z[a+13+k]+z[b+17+k])*z[p+21+k] for k in range(4))
        scores.append(z[34]+.5*(z[a]+z[b+1]+.5*inside+z[p+3])+.25*interaction)
        spans.append((i, j))
    ps = probabilities(scores)
    return ps[0], ps[1], dict(zip(spans, ps[2:], strict=True))


def prior_span(choices):
    return next((s for s, _, vote in choices if vote), None)


def alternatives(x, tokens, z, old, cfg, check):
    # Only score eligible number shapes. Roles on all other messages are still
    # available to the review UI through the auxiliary heads.
    if not x.single:
        return
    words = [w for w, _, _ in tokens]
    price = tokens[words.index("#num")][1:]
    none, _, pairs = joint(tokens, z)
    x.event = .65*x.event+.35*(1-none)
    item_scores = {s: p for s, p, _ in x.options["item"]}
    paid_score = next(p for s, p, _ in x.options["paid"] if s == price)
    evidence = (x.ready+x.reason["clear"]+x.roles[price]["paid"]+paid_score)/4
    old_fields = ten.fields(old, cfg["fields"])
    previous = {k: prior_span(v) for k, v in old.options.items()}
    recent = {k: (v["start"], v["end"]) if v else None for k, v in old_fields.items()}
    recent_score = ten.eligibility(old, old_fields, cfg["ready"])
    # Never let legacy models select which candidates the standalone model sees.
    # The shortlist depends only on joint probability and current item pointers.
    candidates = []
    for (i, j), probability in pairs.items():
        item = (tokens[i][1], tokens[j][2])
        auxiliary = evidence*item_scores[item]
        candidates.append((probability+auxiliary, i, j, item, probability, auxiliary))
    for _, i, j, item, probability, auxiliary in sorted(candidates, reverse=True)[:5]:
        payload = dict(item=item, paid=price, bill=None)
        support = (.6*old.eligible*(payload == previous)+.4*recent_score*(payload == recent))
        verified = verifier.score(check, words, i, j) if check else 0.
        x.candidates.append(Candidate(item, price, probability, auxiliary, verified, support))


def infer(rows, raw, previous, verify=True):
    cfg = json.loads(ten.RECIPE.read_bytes())["v10"]
    check = json.loads(verifier.CHECK.read_bytes()) if verify else None
    output = {}
    for r in rows:
        z, old = raw[r.id], previous[r.id]
        tokens = tokenize(r.text)
        votes = {}
        for k, choices in old.options.items():
            s = prior_span(choices)
            votes[k] = dict(start=s[0], end=s[1]) if s else None
        roles, options = ten.decode(tokens, compact(z), votes)
        x = Input(probabilities(z[:10]), probabilities(z[10:12])[1], probabilities(z[12:14])[1],
                  dict(zip(CLASSES, probabilities(z[14:21]), strict=True)), options, roles, safe_amount(r.text),
                  ten.intent(old, cfg["intent"]), ten.event_score(old, cfg["event"]), old.eligible, [])
        alternatives(x, tokens, z, old, cfg, check)
        output[r.id] = x
    return output


def choose(x, cfg):
    best, value = None, 0.
    for c in x.candidates:
        neural = (1-cfg["aux"])*c.joint+cfg["aux"]*c.auxiliary
        supported = (1-cfg["prior"])*neural+cfg["prior"]*c.prior
        score = (1-cfg["checker"])*supported+cfg["checker"]*c.verified
        if score > value:
            best, value = c, score
    if not best:
        return 0., None
    return value, dict(item=dict(start=best.item[0], end=best.item[1], score=value),
                       paid=dict(start=best.paid[0], end=best.paid[1], score=value), bill=None)


def classify(x, recipe):
    vector = intent(x, recipe["intent"])
    score = event_score(x, recipe["event"])
    event = score >= recipe["event"]["cutoff"]
    value, payload = choose(x, recipe["ready"]) if event else (0., None)
    ready = value >= recipe["ready"]["cutoff"]
    selected = payload if ready else fields(x, recipe["fields"]) if event else dict.fromkeys(FIELDS)
    return vector, dict(event=event, eventScore=score, ready=ready, readyScore=value, spans=selected,
                        reason=reason(x, event, selected, ready))
