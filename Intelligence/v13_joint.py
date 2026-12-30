"""A conditional distribution over a hold and every grounded item/payment pair."""
from dataset import ROOT
from model import probabilities
from v11_network import GLOBAL, LOCAL
from v12_candidates import gate_features, span_features, clipped

V13 = ROOT / "V13"
FULL = V13 / "joint.json"
CONTROL = V13 / "control.json"


def features(s, z):
    """Shared evidence shifts all purchases relative to hold. Boundaries distinguish pairs."""
    gate = gate_features(s)
    words = s.words
    p = words.index("#num")
    offset = GLOBAL + LOCAL*p
    roles = [z[offset+5+k] + .5*z[24+k] for k in range(8)]
    for family, scores in (("intent", z[:10]), ("reason", z[14:21]), ("role", roles)):
        for k, q in enumerate(probabilities(scores)):
            gate[family+str(k)] = q
    gate["count"] = min(len(s.alternatives), 16)/16
    spans = []
    for rank, c in enumerate(s.alternatives):
        f = span_features(s, c, rank)
        i, j = c.i, c.j
        surrounding = ["^", *words[:i], "_", *words[j+1:], "$"]
        # Use the known insertion position even when the message contains a literal "_".
        at = i+1
        for size in (2, 3, 4):
            for a in range(max(0, at-size+1), min(at+1, len(surrounding)-size+1)):
                f["ctx:"+" ".join(surrounding[a:a+size])] = .42
        for name, edge, direction in (("first", i, -1), ("last", j, 1)):
            side = words[edge+direction] if 0 <= edge+direction < len(words) else "^"
            f[name+":"+side+" "+words[edge]] = .35
            f[name+"suffix:"+side+" "+words[edge][-3:]] = .24
        f["distance"] = min(8, min(abs(i-p), abs(j-p)))/8
        f["relative"] = clipped(c.joint/max(1e-9, s.eligible["best"]))
        f["support"] = c.auxiliary
        f["jointPersonal"] = c.joint*s.eligible["personal"]
        f["pointerEvent"] = c.pointer*s.event
        spans.append(f)
    return gate, spans


def distribution(gate, spans):
    # Hold is the reference class. There is one cross-entropy loss per message.
    return probabilities([0., *(gate + u for u in spans)])


def posterior(model, features):
    def dot(weights, x):
        return sum(weights.get(k, 0.)*v for k, v in sorted(x.items()))
    gate, spans = features
    return distribution(dot(model["gate"], gate), [dot(model["span"], f) for f in spans])
