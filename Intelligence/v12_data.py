"""New source partitions and historical duplicate checks for V12."""
from hashlib import sha256

import v7_data
from v9_data import read_csv, partition
import v10_data
import v11_data
from v12_oof import V12


def load(split):
    return v7_data.load(split, V12)


def development():
    return v11_data.development() | {"publicDev12": load("dev")}


def seen_before():
    ids, buckets = v10_data.seen_before()
    for corpus, splits in ((v10_data, ("contrasts", "train", "blind", "public", "dev")),
                            (v11_data, ("train", "dev", "public"))):
        for split in splits:
            for r in corpus.load(split):
                if not v10_data.insert(ids, buckets, r.id, r.text):
                    raise ValueError(f"Duplicated historical text {r.id}")
    return ids, buckets


def audit():
    from V12.verify_pool import verify_pool
    from V12.verify_writing import verify_writing

    v11_data.audit()
    verify_pool(V12)
    verify_writing(V12)
    ids, buckets = seen_before()
    credits = read_csv(V12 / "credits.csv")
    refs = {c["id"]: c for c in credits}
    if len(refs) != len(credits):
        raise ValueError("Repeated attribution ID")
    earlier = [r for name in ("train", "heldout", "hardware") for r in read_csv(V12.parent/"V3"/(name+".csv"))]
    blocked = {r["repo"].split("/")[0].casefold() for r in earlier}
    authors = {}
    stats = {}
    for split in ("train", "dev", "public"):
        rows = load(split)
        for r in rows:
            ref = refs.pop(r.id)
            if r.id.startswith("V12D") and any(
                    ref[name].casefold() in blocked for name in ("author", "last_editor") if ref[name]):
                raise ValueError(f"Prior GitHub contributor at {r.id}")
            if (not r.id.startswith(("V12D", "V12P")) or partition(ref["author_group"]) != split
                    or not v10_data.insert(ids, buckets, r.id, r.text)
                    or ref["sha256"] != sha256(r.text.encode()).hexdigest()
                    or authors.setdefault(ref["author_group"], split) != split):
                raise ValueError(f"Duplicate or source mismatch at {r.id}")
        stats[split] = dict(messages=len(rows), events=sum(r.event for r in rows),
                            ready=sum(r.ready for r in rows), prices=sum(bool(r.paid) for r in rows))
    if refs:
        raise ValueError("Unused source credits")
    return stats


if __name__ == "__main__":
    print(audit())
