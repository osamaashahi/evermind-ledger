"""V10 partition boundaries and training supervision. No credit fields enter the models."""
from dataset import ROOT
from v5_data import signatures
import v7_data
import v9_data
from v9_data import read_csv, partition, annotations

V10 = ROOT / "V10"
ROLES = ("paid", "bill", "quantity", "time", "identifier", "rate", "estimate", "other")


def load(split):
    return v7_data.load(split, V10)


def roles(split):
    rows = load(split)
    records = read_csv(V10 / (split + "_roles.csv"))
    tags = {}
    for r, record in zip(rows, records, strict=True):
        labels = record["roles"].split()
        nums = v7_data.NUM.findall(r.text)
        if (record["id"] != r.id or len(labels) != len(nums) or set(labels)-set(ROLES)):
            raise ValueError(f"Invalid numerical annotations at {r.id}")
        for field in ("paid", "bill"):
            assigned = [n for n, label in zip(nums, labels, strict=True) if label == field]
            expected = getattr(r, field)
            if assigned != ([expected] if expected else []):
                raise ValueError(f"Disagreement at {r.id} for {field}")
        tags[r.id] = labels
    return tags


def training(extra=True):
    rows = v9_data.training() + load("contrasts")
    return rows + (load("train") if extra else [])


def development():
    return v9_data.development() | {"publicDev10": load("dev")}


def previous():
    return v9_data.previous() + [r for name in ("blind", "train", "dev", "public", "contrasts")
                                for r in v9_data.load(name)]


def seen_before():
    old = previous()
    return {r.id for r in old}, [set(g) for g in zip(*(signatures(r.text) for r in old))]


def insert(ids, buckets, key, text):
    sig = signatures(text)
    if key in ids or any(s in seen for s, seen in zip(sig, buckets, strict=True)):
        return False
    ids.add(key)
    for s, seen in zip(sig, buckets, strict=True):
        seen.add(s)
    return True


def audit(sources=None):
    import hashlib
    from V8.verify_archive import by_id, require
    from V9.verify_sources import CHANGES, reconstruct
    from V10.verify_pool import verify_pool

    v9_data.audit()
    verify_pool(V10, sources)
    ids, buckets = seen_before()
    refs = by_id(read_csv(V10 / "credits.csv"), "id")
    old = read_csv(ROOT/"V9/credits.csv") + read_csv(ROOT/"V8/archive_credits.csv") + read_csv(ROOT/"V3/answers.csv")
    blocked = {r.get("author_group") for r in old}
    credited = {r["author_url"] for r in old}
    used = {(r["author_url"].split("/users/")[0], r.get("post_id", r["post_url"].split("/")[-1])) for r in old}
    records, stats, authors = {}, {}, {}
    for split in ("contrasts", "blind", "train", "dev", "public"):
        rows = load(split)
        roles(split)
        for r in rows:
            require(insert(ids, buckets, r.id, r.text), f"Repeated example {r.id}")
            if split in ("contrasts", "blind"):
                require(r.id.startswith("V10S" if split == "contrasts" else "V10B"), r.id)
                continue
            ref = refs[r.id]
            group, profile = ref["author_group"], ref["author_url"]
            post = (profile.split("/users/")[0], ref["post_id"])
            require(group not in blocked and profile not in credited and post not in used, r.id)
            require(partition(group) == split and authors.setdefault(profile, group) == group, r.id)
            require(len(group) == 64 and int(group, 16) >= 0, r.id)
            require(hashlib.sha256(r.text.encode()).hexdigest() == ref["sha256"], r.id)
            used.add(post)
            records[r.id] = dict(text=r.text)
        stats[split] = dict(rows=len(rows), events=sum(r.event for r in rows), ready=sum(r.ready for r in rows))
    require(records.keys() == refs.keys(), "Expected one credit per public excerpt")
    travel = {k: r for k, r in refs.items() if k.startswith("V10T")}
    selected, groups, names = {}, {}, {}
    site = "https://travel.stackexchange.com"
    for key, ref in travel.items():
        post, url = ref["post_id"], ref["author_url"]
        selected["travel", post] = key
        groups[url] = ref["author_group"]
        for role in ("author", "last_editor"):
            link = ref[role+"_url"]
            if not link and role == "last_editor":
                require(not ref[role], key)
                continue
            uid = link.rsplit("/", 1)[-1]
            require(link == site+"/users/"+uid and ref[role], key)
            require(names.setdefault(("travel", uid), ref[role]) == ref[role], key)
        version = ref["license"].split()[-1]
        require(ref["license"] in ("CC BY-SA 3.0", "CC BY-SA 4.0"), key)
        require(ref["license_url"] == f"https://creativecommons.org/licenses/by-sa/{version}/", key)
        require(ref["changes"] == CHANGES and ref["history_url"] == f"{site}/posts/{post}/revisions", key)
        require(ref["post_url"] in (f"{site}/q/{post}", f"{site}/a/{post}"), key)
        require("2011-06" <= ref["created"] < "2021-08" and ref["last_edit"] < "2021-08", key)
        require(0 <= int(ref["start"]) == int(ref["end"]) - len(records[key]["text"]), key)
    if sources:
        reconstruct(sources/"v9", selected, travel, records, names, groups)
    return stats


if __name__ == "__main__":
    import argparse
    from pathlib import Path

    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sources", type=Path)
    print(audit(parser.parse_args().sources))
