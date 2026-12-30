"""Choose V6 components using development only. One objective for all three decisions."""
import argparse
from dataclasses import dataclass
from itertools import product
import json
from math import log
from pathlib import Path

from dataset import LABELS
from model import probabilities, scores
from train import RESULTS, publish, results, top
from v4_data import FOLLOWUP
from v5_base import CONTROL, predict as multiview
from v6_data import development
from v6_fit import LEXICAL
from v6_model import MODEL, NB, RECIPE, predict, single_number

REPORT = RESULTS / "v6_validation.json"
ARMS = ("v4b", "retrained", "lexical6", "multiview6", "heads")
CUTOFFS = tuple(i / 100 for i in range(5, 100))
TARGET = .98
CLARIFY = LABELS.index("clarify")


@dataclass
class Output:
    scores: list
    event: float
    ready: float
    eligible: bool


def infer(rows, old_lex, old_multi, new_multi):
    model = json.loads(MODEL.read_bytes())
    lexical = json.loads(LEXICAL.read_bytes())
    output = {}
    for r in rows:
        labels, event, ready = predict(model, r.text)
        components = [old_lex[r.id], old_multi[r.id], scores(lexical, r.text), new_multi[r.id], labels]
        output[r.id] = Output(components, event, ready, single_number(r.text))
    return output


def blend(outputs, config):
    selected = [(v, w) for v, w in zip(outputs, config["weights"], strict=True) if w]
    if len(selected) == 1:
        return list(selected[0][0])
    if config["method"] == "linear":
        return [sum(w*v[i] for v, w in selected) for i in range(len(LABELS))]
    return probabilities([sum(w*log(max(v[i], 1e-10)) for v, w in selected) for i in range(len(LABELS))])


def event_score(output, v, config):
    # A completed but incomplete payment may legitimately have a clarify label.
    p = v[0] + config["clarify"] * v[CLARIFY]
    return (1-config["context"]) * output.event + config["context"] * p


def ready_score(output, v, event, config):
    # Include the cost of upstream misses. Ineligible cases can never qualify.
    if not (event and output.eligible):
        return 0.
    return (1-config["context"]) * output.ready + config["context"] * v[0]


def classify(output, recipe):
    vector = blend(output.scores, recipe["intent"])
    event = event_score(output, vector, recipe["event"])
    detected = event >= recipe["event"]["cutoff"]
    ready = ready_score(output, vector, detected, recipe["ready"])
    return vector, dict(eventScore=event, readyScore=ready, event=detected,
                        ready=ready >= recipe["ready"]["cutoff"])


def metrics(tp, fp, positives, n):
    return dict(captured=tp, false=fp, missed=positives-tp, held=n-positives-fp,
                precision=tp/(tp+fp) if tp+fp else 0., recall=tp/positives,
                routingAccuracy=(n-positives+tp-fp)/n)


def rank(groups):
    names = ["precision", "recall", "routingAccuracy"]
    if "accuracy" in groups[0]:
        names.append("accuracy")
    means = {name: sum(g[name] for g in groups)/len(groups) for name in names}
    deficits = [max(0., TARGET-v) for v in means.values()]
    return (max(deficits), sum(deficits), -means["recall"], -means["precision"])


def select_cutoff(config, groups):
    # A histogram replaces repeated sweeps over the full corpus at each cutoff.
    from bisect import bisect_right
    stats = {t: {} for t in CUTOFFS}
    for name, (examples, correct) in groups.items():
        pos = sum(truth for truth, _ in examples)
        buckets = [[0, 0] for _ in range(len(CUTOFFS)+1)]
        for truth, score in examples:
            buckets[bisect_right(CUTOFFS, score)][int(truth)] += 1
        tp = fp = 0
        for i in reversed(range(len(CUTOFFS))):
            neg, yes = buckets[i+1]
            tp += yes
            fp += neg
            counts = metrics(tp, fp, pos, len(examples))
            if correct is not None:
                counts.update(correct=correct, accuracy=correct/len(examples))
            stats[CUTOFFS[i]][name] = counts
    key, cutoff = min((rank(list(by_set.values())), t) for t, by_set in stats.items())
    return dict(rank=key, config=dict(config, cutoff=cutoff), bySet=stats[cutoff])


def intent_trials(dev, predictions):
    trials = []
    for counts in product(range(5), repeat=len(ARMS)):
        if sum(counts) != 4:
            continue
        for method in (("linear",) if 4 in counts else ("linear", "log")):
            config = dict(weights=[n/4 for n in counts], method=method)
            groups = {}
            for name, rows in dev.items():
                examples = []
                correct = 0
                for row in rows:
                    v = blend(predictions[row.id].scores, config)
                    winner = top(v)
                    correct += winner == row.label
                    examples.append((row.label == "purchase", v[0] if winner == "purchase" else 0.))
                groups[name] = examples, correct
            trials.append(select_cutoff(config, groups))
    return sorted(trials, key=lambda t: t["rank"])


def select(dev, predictions):
    intents = intent_trials(dev, predictions)
    intent = intents[0]["config"]
    inputs = [(r, predictions[r.id], blend(predictions[r.id].scores, intent)) for r in dev["layeredDev"]]
    events = []
    for weight in (0., .25, .5, .75):
        for clarify in ((0.,) if not weight else (0., .5, 1.)):
            config = dict(context=weight, clarify=clarify)
            xs = [(r.event, event_score(out, v, config)) for r, out, v in inputs]
            events.append(select_cutoff(config, {"layeredDev": (xs, None)}))
    events.sort(key=lambda t: t["rank"])
    event = events[0]["config"]
    readiness = []
    for weight in (0., .25, .5, .75):
        config = dict(context=weight)
        xs = [(r.ready, ready_score(out, v, event_score(out, v, event) >= event["cutoff"], config))
              for r, out, v in inputs]
        readiness.append(select_cutoff(config, {"layeredDev": (xs, None)}))
    readiness.sort(key=lambda t: t["rank"])
    recipe = dict(labels=LABELS, components=ARMS, intent=intent, event=event, ready=readiness[0]["config"])
    return recipe, dict(intent=intents, event=events, ready=readiness)


def run(source, check):
    dev = development()
    rows = sum(dev.values(), [])
    old = json.loads(FOLLOWUP.read_bytes())
    lexical = {r.id: scores(old, r.text) for r in rows}

    def by_id(path):
        return {r.id: v for r, v in zip(rows, multiview(source, path, rows), strict=True)}

    predictions = infer(rows, lexical, by_id(CONTROL), by_id(NB))
    recipe, report = select(dev, predictions)
    publish(RECIPE, results(recipe), check)
    publish(REPORT, results(report), check)
    print(recipe)
    for task, trials in report.items():
        print(task, len(trials), trials[0])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--check", action="store_true")
    args = parser.parse_args()
    run(args.source, args.check)
