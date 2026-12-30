"""V11 training boundaries. Keep test membership out of both fitting stages."""
from dataset import ROOT
import v7_data
import v10_data

V11 = ROOT / "V11"


def load(split):
    return v7_data.load(split, V11)


def training(extra=True):
    return v10_data.training() + (load("train") if extra else [])


def development():
    return v10_data.development() | {"publicDev11": load("dev")}


def audit():
    """Validate both collections and the union against every previous generation."""
    from hashlib import sha256
    from v9_data import partition, read_csv
    from V11.verify_dialog import verify_dialog
    from V11.verify_pool import verify_pool

    v10_data.audit()
    verify_dialog()
    verify_pool(V11)
    ids, buckets = v10_data.seen_before()
    for split in ("blind", "train", "dev", "public", "contrasts"):
        for row in v10_data.load(split):
            if not v10_data.insert(ids, buckets, row.id, row.text):
                raise ValueError("Duplicate V10 row")
    refs = read_csv(V11 / "credits.csv")
    credits = {r["id"]: r for r in refs}
    if len(credits) != len(refs):
        raise ValueError("Duplicate credit")
    previous = [r for path in ("V9/credits.csv", "V10/credits.csv", "V8/archive_credits.csv", "V3/answers.csv")
                for r in read_csv(ROOT/path)]
    blocked = {r.get("author_group") for r in previous}
    profiles = {r["author_url"] for r in previous}
    posts = {(r["author_url"].split("/users/")[0], r.get("post_id", r["post_url"].split("/")[-1]))
             for r in previous}
    stats = {}
    for split in ("train", "dev", "public"):
        rows = load(split)
        for r in rows:
            ref = credits.pop(r.id)
            if not v10_data.insert(ids, buckets, r.id, r.text):
                raise ValueError(f"Duplicate text or ID at {r.id}")
            group, profile = ref["author_group"], ref["author_url"]
            post = (profile.split("/users/")[0], ref["post_id"])
            if (not r.id.startswith(("V11P", "V11D")) or partition(group) != split
                    or group in blocked or profile in profiles or post in posts
                    or sha256(r.text.encode()).hexdigest() != ref["sha256"]):
                raise ValueError(f"Invalid attribution or split at {r.id}")
        for prefix in ("V11P", "V11D"):
            subset = [r for r in rows if r.id.startswith(prefix)]
            stats[split+prefix] = dict(rows=len(subset), events=sum(r.event for r in subset),
                                       paid=sum(bool(r.paid) for r in subset), ready=sum(r.ready for r in subset))
    if credits:
        raise ValueError("Unused V11 credits")
    return stats


if __name__ == "__main__":
    print(audit())
