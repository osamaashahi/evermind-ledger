"""Score raw numeric roles and legacy extractors' final monetary assignments separately."""
from collections import Counter
import csv

from v7_data import NUM
from v10_data import ROLES, roles

THREE = ("paid", "bill", "other")
DIRECT = {"public10": "public", "publicDev10": "dev", "blind10": "blind"}


def measure(examples, classes):
    cells = Counter(examples)
    total = sum(cells.values())
    by_role = {}
    for role in classes:
        tp = cells[role, role]
        pos = sum(cells[role, k] for k in classes)
        emitted = sum(cells[k, role] for k in classes)
        by_role[role] = dict(required=pos, emitted=emitted, captured=tp,
                             precision=tp/emitted if emitted else None,
                             recall=tp/pos if pos else None,
                             f1=2*tp/(pos+emitted) if pos+emitted else None)
    correct = sum(cells[k, k] for k in classes)
    included = [v["f1"] for v in by_role.values() if v["required"]]
    return dict(total=total, correct=correct, accuracy=correct/total if total else None,
                macroF1=sum(included)/len(included) if included else None, byRole=by_role,
                confusion={k: {j: cells[k, j] for j in classes} for k in classes})


def positions(rows, annotations):
    for r in rows:
        matches = list(NUM.finditer(r.text))
        counts = Counter(m[0] for m in matches)
        for index, match in enumerate(matches):
            value = match[0]
            if r.id in annotations:
                label = annotations[r.id][index]
            elif value in (r.paid, r.bill) and counts[value] > 1:
                # Historical literal-only annotations cannot disambiguate the offset.
                continue
            else:
                label = "paid" if value == r.paid else "bill" if value == r.bill else "other"
            yield r.id, match.span(), label


def final(spans, interval):
    for field in ("paid", "bill"):
        s = spans[field]
        if s and (s["start"], s["end"]) == interval:
            return field
    return "other"


def evaluate(name, rows, layers, networks, native, annotations):
    items = list(positions(rows, annotations))
    report = {"three": {}}
    for arm in native:
        report["three"][arm] = measure(
            ((y if y in THREE else "other", final(layers[arm][key]["spans"], pos))
             for key, pos, y in items), THREE)
    if name in DIRECT:
        report["eight"] = {}
        for arm, xs in networks.items():
            def predict(key, pos):
                distribution = xs[key].roles[pos]
                return max(distribution, key=distribution.get)
            report["eight"][arm] = measure(((y, predict(key, pos)) for key, pos, y in items), ROLES)
    return report


def references():
    return {k: v for name in DIRECT.values() for k, v in roles(name).items()}


def export(directory, report, sections, networks, layers, native):
    with (directory / "roles.csv").open("x", newline="", encoding="utf8") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(["dataset", "task", "model", "total", "accuracy", "macroF1", "role", "required",
                    "emitted", "captured", "precision", "recall", "f1"])
        for name, tasks in report["roles"].items():
            for task, models in tasks.items():
                for arm, table in models.items():
                    for role, stats in table["byRole"].items():
                        w.writerow([name, task, arm, table["total"], table["accuracy"], table["macroF1"],
                                    role, *(stats[k] for k in ("required", "emitted", "captured",
                                                             "precision", "recall", "f1"))])
    annotations = references()
    with (directory / "numbers.csv").open("x", newline="", encoding="utf8") as f:
        w = csv.writer(f, lineterminator="\n")
        w.writerow(["dataset", "id", "start", "end", "expected", *("raw_"+k for k in networks),
                    *("selected_"+k for k in native)])
        for name in DIRECT:
            rows = (sections["groups"] | sections["development"])[name]
            for key, pos, y in positions(rows, annotations):
                raw = [xs[key].roles[pos] for xs in networks.values()]
                w.writerow([name, key, *pos, y, *(max(p, key=p.get) for p in raw),
                            *(final(layers[k][key]["spans"], pos) for k in native)])
