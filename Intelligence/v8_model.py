"""Read-only joint transaction proposals. All monetary values are exact source slices."""
from dataclasses import dataclass, replace
import json
from math import log

from v6_train import blend
import v7_data
import v7_model
from v7_fit import reasons
from v8_data import V8
import v8_rank
import v8_verify

RECIPE = V8 / "recipe.json"


@dataclass
class Input:
    previous: v7_model.Evidence
    labels: list
    outcomes: list
    reason: dict
    table: list


def infer(rows, previous):
    verify, why, spans, ranker = (json.loads(p.read_bytes()) for p in
                                 (v8_verify.VERIFY, v8_verify.REASONS, v8_rank.SPANS, v8_rank.MODEL))
    return {r.id: Input(previous[r.id], *v8_verify.predict(verify, r.text), reasons(why, r.text),
                        v8_rank.scores(ranker, spans, r.text)) for r in rows}


def intent(x, cfg):
    return blend([x.previous.vector, x.labels], cfg)


def event_score(x, cfg):
    values = (x.previous.event, x.previous.report, 1-x.outcomes[0])
    return sum(v*w for v, w in zip(values, cfg["weights"], strict=True))


def compatibility(reason, choice):
    item, paid, bill = choice
    p = reason["mixed"]
    if not item:
        p += reason["missing_item"]
    if bill or not (item and not paid):
        p += reason["share"]
    if item and not bill:
        if paid:
            p += reason["clear"]
        else:
            p += reason["missing_price"] + reason["rate"] + reason["estimate"]
    return log(.01 + p)


def fields(x, cfg):
    table = x.table
    if weight := cfg["context"]:
        # A reason is soft evidence. Never invent a price from a question or a previous turn.
        table = [(options, a+delta, b+delta) for options, a, b in x.table
                 for delta in [weight * compatibility(x.reason, options)]]
    return v8_rank.decode(table, cfg["joint"])


def eligibility(x, spans, cfg):
    if not (x.previous.single and spans["item"] and spans["paid"] and not spans["bill"]):
        return 0.
    values = (x.previous.ready, x.outcomes[2], x.reason["clear"], x.previous.reason["clear"])
    score = sum(v*w for v, w in zip(values, cfg["weights"], strict=True))
    certainty = min(spans[k]["score"] for k in ("item", "paid"))
    return score * (1 - cfg["confidence"]*(1-certainty))


def classify(x, recipe, chosen=None):
    vector = intent(x, recipe["intent"])
    score = event_score(x, recipe["event"])
    event = score >= recipe["event"]["cutoff"]
    if chosen is None:
        chosen = fields(x, recipe["fields"])
    selected = chosen if event else dict.fromkeys(v7_data.FIELDS)
    value = eligibility(x, selected, recipe["ready"]) if event else 0.
    ready = value >= recipe["ready"]["cutoff"]
    evidence = replace(x.previous, reason=x.reason)
    reason = v7_model.reason(evidence, event, selected, ready)
    return vector, dict(event=event, eventScore=score, ready=ready, readyScore=value, spans=selected, reason=reason)
