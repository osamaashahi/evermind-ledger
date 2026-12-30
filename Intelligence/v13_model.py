"""Rank grounded purchases against hold, using event evidence without an early veto."""
from dataclasses import dataclass, replace
import json

from v7_data import FIELDS
from v7_model import reason
from v10_model import event_score, fields, intent
import v12_candidates as generator
import v12_model as previous
from v13_joint import V13, CONTROL, FULL, features, posterior

RECIPE = V13/"recipe.json"


@dataclass
class Pair:
    item: tuple
    paid: tuple
    previous: float
    scores: dict


def infer(rows, raw, base):
    models = dict(full=json.loads(FULL.read_bytes()), control=json.loads(CONTROL.read_bytes()))
    cfg = json.loads(previous.RECIPE.read_bytes())["hybrid12"]
    out = {}
    for r in rows:
        old = base[r.id]
        x = out[r.id] = replace(old, candidates=[])
        s = generator.make(r.text, raw[r.id])
        if not s:
            if old.candidates:
                raise ValueError("Lost V12 candidates")
            continue
        inputs = features(s, raw[r.id])
        scores = {name: posterior(model, inputs) for name, model in models.items()}
        for i, (c, v) in enumerate(zip(s.alternatives, old.candidates, strict=True), 1):
            if c.item != v.item or c.paid != v.paid:
                raise ValueError("Changed V12 position")
            value, _ = previous.choose(replace(old, candidates=[v]), cfg["ready"])
            x.candidates.append(Pair(c.item, c.paid, value, {k: ps[i] for k, ps in scores.items()}))
    return out


def choose(x, cfg, evidence):
    if not x.candidates:
        return 0., None
    w = cfg["weight"]

    def score(c):
        return (1-w)*c.previous + w*c.scores[cfg["model"]]

    best = max(x.candidates, key=score)
    value = score(best)*(1-cfg["evidence"] + cfg["evidence"]*evidence)
    return value, dict(item=dict(start=best.item[0], end=best.item[1], score=value),
                       paid=dict(start=best.paid[0], end=best.paid[1], score=value), bill=None)


def classify(x, recipe):
    cfg = recipe["ready"]
    evidence = event_score(x, recipe["event"])
    detected = evidence >= recipe["event"]["cutoff"]
    score, payload = choose(x, cfg, evidence) if detected or not cfg["gated"] else (0., None)
    ready = score >= cfg["cutoff"]
    event = detected or ready
    selected = payload if ready else fields(x, recipe["fields"]) if event else dict.fromkeys(FIELDS)
    # Keep the original confidence for auditing. A promoted event is a logical
    # consequence of accepting a proposal, not a new calibrated probability.
    return intent(x, recipe["intent"]), dict(
        event=event, originalEventScore=evidence,
        eventScore=recipe["event"]["cutoff"] if ready and not detected else evidence,
        ready=ready, readyScore=score, spans=selected, reason=reason(x, event, selected, ready))
