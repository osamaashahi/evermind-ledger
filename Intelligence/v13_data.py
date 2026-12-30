"""V13 provenance, split boundaries and historical duplicate exclusions."""
from hashlib import sha256

import v7_data
from v9_data import read_csv, partition
import v10_data
import v12_data
from v13_joint import V13


def load(split):
    return v7_data.load(split, V13)


def development():
    return v12_data.development() | {"publicDev13": load("dev")}


def credits():
    return read_csv(V13/"forum_credits.csv") + read_csv(V13/"dialog_credits.csv")


def seen_before():
    ids, buckets = v12_data.seen_before()
    for name in ("train", "dev", "public"):
        for row in v12_data.load(name):
            if not v10_data.insert(ids, buckets, row.id, row.text):
                raise ValueError("Duplicate V12 row")
    return ids, buckets


def audit():
    from V13.verify_forum import verify_forum
    from V13.verify_dialog import verify_dialog

    v12_data.audit()
    verify_forum(V13)
    verify_dialog(V13)
    ids, buckets = seen_before()
    refs = credits()
    index = {c["id"]: c for c in refs}
    if len(refs) != len(index):
        raise ValueError("Repeated attribution ID")
    past = {r["author_group"] for n in (9, 10, 11, 12)
            for r in read_csv(V13.parent / f"V{n}" / "credits.csv")}
    owners = {r["repo"].split("/")[0].casefold() for name in ("train", "heldout", "hardware")
              for r in read_csv(V13.parent/"V3"/(name+".csv"))}
    stats, authors = {}, {}
    for name in ("train", "dev", "public"):
        rows = load(name)
        for r in rows:
            c = index.pop(r.id)
            group = c["author_group"]
            if c.get("repository", "").split("/")[0].casefold() in owners:
                raise ValueError(f"Prior project owner at {r.id}")
            if (not r.id.startswith(("V13D", "V13F")) or not group or group in past
                    or partition(group) != name or authors.setdefault(group, name) != name
                    or c["sha256"] != sha256(r.text.encode()).hexdigest()
                    or not v10_data.insert(ids, buckets, r.id, r.text)):
                raise ValueError(f"Changed, missing or overlapping source at {r.id}")
        stats[name] = dict(messages=len(rows), groups=sum(s == name for s in authors.values()),
                           events=sum(r.event for r in rows), prices=sum(bool(r.paid) for r in rows),
                           eligible=sum(r.ready for r in rows))
    if index:
        raise ValueError("Unmatched source credits")
    return stats


if __name__ == "__main__":
    print(audit())
