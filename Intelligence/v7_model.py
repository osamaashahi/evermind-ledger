"""One-message, read-only transaction proposals. Preserve the exact source intervals."""
from dataclasses import dataclass
import json

import v6_model
import v6_train
from v7_data import FIELDS
import v7_fit
import v7_spans


@dataclass
class Evidence:
    vector: list
    event: float
    ready: float
    labels: list
    report: float
    complete: float
    reason: dict
    spans: dict
    single: bool


def infer(rows, vectors, base):
    heads, why, spans = (json.loads(p.read_bytes()) for p in
                         (v7_fit.HEADS, v7_fit.WHY, v7_spans.SPANS))
    out = {}
    for r in rows:
        prev = base[r.id]
        out[r.id] = Evidence(vectors[r.id], prev["eventScore"], prev["readyScore"],
                             *v6_model.predict(heads, r.text), v7_fit.reasons(why, r.text),
                             v7_spans.predict(spans, r.text), v6_model.single_number(r.text))
    return out


def intent(x, config):
    return v6_train.blend([x.vector, x.labels], config)


def event_score(x, config):
    return (1-config["weight"]) * x.event + config["weight"] * x.report


def select_spans(x, cutoffs):
    out = {k: s if s and s["score"] >= cutoffs[k] else None for k, s in x.spans.items()}
    if out["paid"] and out["bill"] and out["paid"]["start"] == out["bill"]["start"]:
        # A numeric span can have at most one role. Prefer the bill on ties.
        out["paid" if out["paid"]["score"] <= out["bill"]["score"] else "bill"] = None
    return out


def values(text, spans):
    return {k: text[s["start"]:s["end"]] if s else "" for k, s in spans.items()}


def ready_score(x, event, spans, config):
    if not (event and x.single and spans["item"] and spans["paid"] and not spans["bill"]):
        return 0.
    return sum(w*v for w, v in zip(config["weights"], (x.ready, x.complete, x.reason["clear"]), strict=True))


def reason(x, event, fields, ready):
    if not event:
        return "none"
    if ready:
        return "clear"
    if fields["bill"]:
        return "share"
    if not fields["item"]:
        return "missing_item"
    winner = max(x.reason, key=x.reason.get)
    if winner in ("estimate", "rate", "share", "mixed"):
        return winner
    return "mixed" if fields["paid"] else "missing_price"


def classify(x, recipe):
    vector = intent(x, recipe["intent"])
    score = event_score(x, recipe["event"])
    event = score >= recipe["event"]["cutoff"]
    fields = select_spans(x, recipe["spans"]) if event else dict.fromkeys(FIELDS)
    value = ready_score(x, event, fields, recipe["ready"])
    ready = value >= recipe["ready"]["cutoff"]
    return vector, dict(event=event, eventScore=score, ready=ready, readyScore=value, spans=fields,
                        reason=reason(x, event, fields, ready))
