"""Deterministic grouped cross-validation on the V4-B training corpus only."""
from collections import Counter, defaultdict
import json
import re

from dataset import canonical, training
from model import tokens
import v2_data
import v3_data
import v4_data

N_FOLDS = 5


def training_rows():
    # The earlier fit helpers also open development data. Load just their
    # training inputs here, preserving the order used to fit V4-B.
    rows = training()
    for source in ("voices", "contrasts", "everyday", "clinc_train", "edges"):
        rows.extend(v2_data.load(source))
    rows.extend(v3_data.load("train"))
    rows.extend(v3_data.load("pairs"))
    rows.extend(v4_data.additions())
    rows.extend(v4_data.additions(v4_data.SUPPLEMENT))
    return rows


def _keys(rows):
    owners = {r["id"]: r["repo"].split("/")[0].casefold() for r in v3_data.records("train")}
    for i, row in enumerate(rows):
        key = row.id
        if "-" in key:
            yield i, ("seed", key.split("-")[0])
        elif key.startswith("K"):
            # K001/K002, K003/K004 etc. Removed pairs left gaps in the IDs.
            yield i, ("pair", (int(key[1:]) - 1) // 2)
        elif key.endswith(("P", "N")):
            yield i, ("pair", key[:-1])
        elif key.startswith("G"):
            yield i, ("owner", owners[key])
        yield i, ("canonical", canonical(row.text))
        yield i, ("tokens", tuple(tokens(row.text)))
        # Also merge price changes combined with punctuation changes (e.g. ?).
        masked = re.sub(r"\d+(?:[.,]\d+)*", " 0 ", row.text)
        yield i, ("masked", canonical(masked))


def _groups(rows):
    """Join all overlapping families, owners, pairs and text matches transitively."""
    parent = list(range(len(rows)))

    def root(i):
        while parent[i] != i:
            parent[i] = parent[parent[i]]
            i = parent[i]
        return i

    first = {}
    for i, key in _keys(rows):
        parent[root(i)] = root(first.setdefault(key, i))
    groups = defaultdict(list)
    for i in range(len(rows)):
        groups[root(i)].append(i)
    return list(groups.values())


def folds(rows):
    """Return one zero-based fold per row. Labels are used only for stratification."""
    groups = _groups(rows)
    groups.sort(key=lambda group: (-len(group), min(rows[i].id for i in group)))
    totals = Counter(r.label for r in rows)
    counts = [Counter() for _ in range(N_FOLDS)]
    sizes = [0] * N_FOLDS
    result = [None] * len(rows)
    for group in groups:
        labels = Counter(rows[i].label for i in group)

        def cost(f):
            # Incremental squared imbalance in class counts and total size,
            # normalized by count. Terms constant across folds cancel.
            return (sum(n * counts[f][k] / totals[k] for k, n in sorted(labels.items()))
                    + len(group) * sizes[f] / len(rows))

        fold = min(range(N_FOLDS), key=cost)
        counts[fold].update(labels)
        sizes[fold] += len(group)
        for i in group:
            result[i] = fold
    return result


def audit(rows, assignment):
    if len(rows) != len(assignment) or set(assignment) != set(range(N_FOLDS)):
        raise ValueError("Expected one assignment per row across five nonempty folds")
    keys = defaultdict(set)
    for i, key in _keys(rows):
        keys[key].add(assignment[i])
    leaks = Counter()
    for (kind, _), splits in keys.items():
        leaks[kind] += int(len(splits) > 1)
    if any(leaks.values()):
        raise ValueError(f"Groups split across folds: {dict(leaks)}")
    groups = _groups(rows)
    splits = []
    for f in range(N_FOLDS):
        labels = Counter(row.label for row, fold in zip(rows, assignment) if fold == f)
        splits.append(dict(fold=f, rows=sum(labels.values()), classes=labels,
                           groups=sum(assignment[g[0]] == f for g in groups)))
    return dict(rows=len(rows), groups=len(groups), largest_group=max(map(len, groups)),
                keys=Counter(kind for kind, _ in keys), leaks=leaks, splits=splits)


if __name__ == "__main__":
    data = training_rows()
    print(json.dumps(audit(data, folds(data)), indent=2, sort_keys=True))
