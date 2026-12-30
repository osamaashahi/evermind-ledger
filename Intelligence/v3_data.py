"""Offline V3 research inputs. No downloading, inference or app dependencies."""
import csv
import hashlib
import json
import re

from dataset import LABELS, ROOT, Row
from v2_data import distinct, fit_data, test_data

V3 = ROOT / "V3"
ARCHIVES = ("language", "sentences", "answers", "hardware", "banking")


def records(name):
    with (V3 / f"{name}.csv").open(encoding="utf-8", newline="") as stream:
        return list(csv.DictReader(stream))


def load(name):
    rows = []
    for i, r in enumerate(records(name), start=1):
        key = r.get("id", f"HW{i:03}")
        label = r.get("label", r.get("suggested_intent", "purchase"))
        text = r["text"]
        if label not in LABELS or not text.strip() or not text.isprintable():
            raise ValueError(f"Invalid example {key}")
        amount = r.get("price_span", r.get("amount", ""))
        if amount and amount not in text:
            raise ValueError(f"Unmatched price in {key}")
        if name in ("train", "heldout", "answers", "sentences", "hardware"):
            if label != "purchase" or not amount.strip():
                raise ValueError(f"Expected an explicit price in {key}")
        if name in ARCHIVES and not r["license_url"].startswith("https://creativecommons.org/"):
            raise ValueError(f"Missing source license for {key}")
        rows.append(Row(key, label, text))
    return rows


def split(owner):
    # Partition by the publishing account, never by example or price.
    return "heldout" if int(hashlib.sha256(owner.casefold().encode()).hexdigest(), 16) % 10 == 0 else "train"


def fit_inputs():
    old, recent, development = fit_data()
    public, generated = load("train"), load("pairs")
    distinct(old + recent + development, public + generated)
    return old, recent, development, public, generated


def check_sources():
    notices = json.loads((V3 / "notices.json").read_text(encoding="utf-8"))
    accounts = {}
    used = set()
    for partition in ("train", "heldout"):
        for r in records(partition):
            spans = json.loads(r["price_spans"])
            if (not spans or r["amount"] != spans[0]
                    or any(not s.strip() or s not in r["text"] for s in spans)):
                raise ValueError(f"Missing literal price for {r['id']}")
            owner = r["repo"].split("/")[0].casefold()
            if split(owner) != partition:
                raise ValueError(f"Wrong owner partition for {r['id']}")
            accounts[owner] = accounts.get(owner, 0) + 1
            if accounts[owner] > 25:
                raise ValueError(f"Too many examples from {owner}")
            version = notices[r["repo"]]
            used.add(r["repo"])
            terms = version["license"].lower()
            valid = (version["spdx"] == "MIT" and "permission is hereby granted" in terms) or (
                version["spdx"] == "Apache-2.0" and "apache license" in terms
                and "version 2.0" in terms and "notices" in version)
            if (not re.fullmatch("[0-9a-f]{40}(?:[0-9a-f]{24})?", version["commit"])
                    or not valid
                    or not r["source_url"].startswith(f"https://github.com/{r['repo']}/blob/{version['commit']}/")
                    or not re.search(r"#L[1-9]\d*$", r["source_url"])
                    or not any(c.isalnum() for c in r["amount"])):
                raise ValueError(f"Missing price or untraceable example {r['id']}")
    if set(notices) != used:
        raise ValueError("Unexpected project notice")
    return len(accounts)


def audit():
    old, recent, development, public, generated = fit_inputs()
    tests = test_data()
    additions = {name: load(name) for name in ("heldout", *ARCHIVES)}
    distinct(old + recent + development + sum(tests.values(), []),
             public + generated + sum(additions.values(), []))
    for i in range(0, len(generated), 2):
        yes, no = generated[i:i+2]
        if (yes.label != "purchase" or no.label == "purchase" or
                yes.id[:-1] != no.id[:-1] or yes.id[-1] + no.id[-1] != "PN"):
            raise ValueError(f"Broken contrast pair {yes.id}")
    owners = check_sources()
    return {"owners": owners, "train": len(public), "generated": len(generated),
            **{k: len(v) for k, v in additions.items()}}


if __name__ == "__main__":
    print(audit())
