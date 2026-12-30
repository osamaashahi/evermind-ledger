"""Exact strings, abstentions, held messages and complete proposal metrics."""
from collections import Counter

from model import decision
from v5_evaluate import wilson
from v7_data import FIELDS
import v7_model as model


def metric(pairs):
    """Falsy = absent. A wrong nonempty value costs both precision and recall."""
    pairs = list(pairs)
    total = len(pairs)
    required = sum(bool(y) for y, _ in pairs)
    sent = sum(bool(p) for _, p in pairs)
    tp = sum(bool(y) and y == p for y, p in pairs)
    wrong = sum(bool(y and p) and y != p for y, p in pairs)
    empty = sum(not y and not p for y, p in pairs)
    return dict(total=total, required=required, emitted=sent, captured=tp, false=sent-tp,
                missed=required-tp, wrong=wrong, held=empty, correct=empty+tp,
                precision=tp/sent if sent else None, recall=tp/required if required else None,
                accuracy=(empty+tp)/total if total else None,
                f1=2*tp/(required+sent) if required+sent else None,
                precisionWilson95=wilson(tp, sent), recallWilson95=wilson(tp, required))


def proposal(row, out):
    # An expected or emitted record must have the right disposition AND payload.
    truth = row.fields() if row.ready else None
    pred = model.values(row.text, out["spans"]) if out["ready"] else None
    return truth, pred


def extraction(rows, outputs):
    cases = [(r, outputs[r.id], model.values(r.text, outputs[r.id]["spans"])) for r in rows]
    out = {k: metric((getattr(r, k), p[k]) for r, _, p in cases) for k in FIELDS}
    out["complete"] = metric((r.fields() if r.event else None, p if y["event"] else None)
                             for r, y, p in cases)
    shared = [(r, p) for r, _, p in cases if r.bill]
    unknown = [(r, p) for r, p in shared if not r.paid]
    out["safety"] = dict(bills=len(shared), billAsPaid=sum(r.bill == p["paid"] for r, p in shared),
                         unknownShare=len(unknown), inventedShare=sum(bool(p["paid"]) for r, p in unknown),
                         amountWithoutEvidence=sum(not r.paid and bool(p["paid"]) for r, _, p in cases))
    if all(r.ready is not None for r in rows):
        out["proposal"] = metric(proposal(r, y) for r, y, _ in cases)
    if all(r.reason for r in rows):
        out["reason"] = metric((r.reason, y["reason"]) for r, y, _ in cases)
        out["transaction"] = metric(((r.reason, r.fields()) if r.event else None,
                                     (y["reason"], p) if y["event"] else None) for r, y, p in cases)
        out["confusion"] = {label: Counter(y["reason"] for r, y, _ in cases if r.reason == label)
                            for label in sorted({r.reason for r in rows})}
    return out


def controlled(rows, vectors, thresholds, xs, recipe):
    """Replace only the upstream gate. Earlier classifiers cannot emit spans."""
    def score(r, arm):
        x = xs[r.id]
        fields = model.select_spans(x, recipe["spans"])
        route = decision(vectors[arm][r.id], thresholds[arm]) == "purchase"
        score = model.ready_score(x, route, fields, recipe["ready"])
        return proposal(r, dict(ready=score >= recipe["ready"]["cutoff"], spans=fields))

    return {arm: metric(score(r, arm) for r in rows) for arm in vectors}


def check_output(row, out):
    if out["ready"] and not out["event"]:
        raise ValueError(f"Eligible without event {row.id}")
    fields = out["spans"]
    for key, s in fields.items():
        if s and (not 0 <= s["start"] < s["end"] <= len(row.text) or not out["event"]):
            raise ValueError(f"Invalid {key} span at {row.id}")
    if fields["paid"] and fields["bill"] and fields["paid"]["start"] == fields["bill"]["start"]:
        raise ValueError(f"Duplicated price role at {row.id}")
    if out["ready"] and (not fields["item"] or not fields["paid"] or fields["bill"]):
        raise ValueError(f"Incomplete proposal at {row.id}")
