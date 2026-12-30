"""Expanded V11 candidate sets and conditional acceptance of complete transactions."""
from dataclasses import dataclass, replace
import json

from v7_data import FIELDS
from v7_model import reason
from v10_model import intent, event_score, fields
import v10_model as ten
import v11_model as eleven
import v11_verify as legacy
import v12_candidates as generator
import v12_verify as verify
from v12_oof import V12

RECIPE = V12 / "recipe.json"


@dataclass
class Candidate:
    item: tuple
    paid: tuple
    joint: float
    prior: float
    checks: dict


def infer(rows, raw, inputs, previous):
    old_recipe = json.loads(ten.RECIPE.read_bytes())["v10"]
    original = json.loads(legacy.CHECK.read_bytes())
    models = dict(control=json.loads(verify.CONTROL.read_bytes()), full=json.loads(verify.CHECK.read_bytes()))
    result = {}
    for row in rows:
        key = row.id
        base = inputs[key]
        s = generator.make(row.text, raw[key])
        # Preserve the original event and review outputs even for newly
        # supported notation. Only proposal selection changes.
        x = result[key] = replace(base, candidates=[], single=generator.supported(row.text))
        if not s:
            continue
        old = previous[key]
        previous_spans = {k: eleven.prior_span(v) for k, v in old.options.items()}
        recent_fields = ten.fields(old, old_recipe["fields"])
        recent_spans = {k: (v["start"], v["end"]) if v else None for k, v in recent_fields.items()}
        recent_score = ten.eligibility(old, recent_fields, old_recipe["ready"])
        gate = generator.gate_features(s)
        spans = [generator.span_features(s, c, i) for i, c in enumerate(s.alternatives)]
        scores = {name: verify.score(model, gate, spans) for name, model in models.items()}
        first = {c.item: c for c in base.candidates}
        for i, c in enumerate(s.alternatives):
            target = dict(item=c.item, paid=c.paid, bill=None)
            prior = .6*old.eligible*(target == previous_spans)+.4*recent_score*(target == recent_spans)
            checks = {k: vs[i] for k, vs in scores.items()}
            checks["old"] = (first[c.item].verified if c.item in first
                             else legacy.score(original, s.words, c.i, c.j))
            x.candidates.append(Candidate(c.item, c.paid, c.joint, prior, checks))
        if base.single and [c.item for c in x.candidates[:5]] != [c.item for c in base.candidates]:
            raise ValueError("Candidate expansion lost a V11 option")
    return result


def choose(x, cfg):
    best, value = None, 0.
    for c in x.candidates:
        raw = (1-cfg["prior"])*c.joint+cfg["prior"]*c.prior
        score = (1-cfg["weight"])*raw+cfg["weight"]*c.checks[cfg["checker"]]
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
