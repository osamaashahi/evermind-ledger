"""Check the V11P forum credits, account splits and optional archive reconstruction."""
import argparse
import csv
import gzip
import hashlib
import html
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET

if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from V8.verify_archive import by_id, require, rows
from V9.verify_sources import CHANGES, author_group, source as csv_source
from v9_data import partition

BASE = Path(__file__).resolve().parent
SITES = ("bicycles", "beer", "lifehacks", "coffee", "travel")
XML = {
    "coffee": "samples_coffee.stackexchange.com_",
    "travel": "code_Stack-searcher_dataset_sample_travel.stackexchange.com_",
}
DIGESTS = {
    "code_Stack-searcher_dataset_sample_travel.stackexchange.com_Comments.xml":
        "a07b24ae0ec7286d2149387ae6c4ea0a4795ba7f5cba504bb20f08ac99e5fc4c",
    "code_Stack-searcher_dataset_sample_travel.stackexchange.com_Posts.xml":
        "45f13ed951146d084e1977c1849876d387f79545df484e35364a63ffb2f92e2d",
    "code_Stack-searcher_dataset_sample_travel.stackexchange.com_Users.xml":
        "1b3cd3cbe837a037d5fde701c4dd48ed20ec56b8fce4da988782c48d77a36beb",
    "samples_coffee.stackexchange.com_Comments.xml":
        "59c16df59a28b5be90100b72d4285573c93bf50c96ea64f80ec2ab0257956c25",
    "samples_coffee.stackexchange.com_Posts.xml":
        "f56804179d5b088abe31964b9650690ced739e1157b1015b523919dcc6f2a9c0",
    "samples_coffee.stackexchange.com_Users.xml":
        "9574f2fad919de05a35865349da78a8e934c6eeda4bfc97975bc3dbc336fc768",
    "data_Posts.csv.gz": "40ccfd923e0a694523a38015bc9301fbfc6245ea48824f1f65c10c7f5cd04911",
    "data_Users.csv.gz": "ce4ec00dca19c5a2213acc770896086efade69e99532100f53b2ab03c611c906",
}


def source(sources, site, xml, table, ids):
    if site not in XML:
        yield from csv_source(sources / "v9", site, table, ids)
        return

    filename = XML[site] + table + ".xml" if xml else "data_" + table + ".csv.gz"
    path = sources / "v11" / "sources" / filename
    with path.open("rb") as file:
        require(hashlib.file_digest(file, "sha256").hexdigest() == DIGESTS[filename], filename)
    if xml:
        field = "PostId" if table == "Comments" else "Id"
        for _, element in ET.iterparse(path, events=("end",)):
            if element.tag == "row" and element.get(field) in ids:
                yield element.attrib.copy()
            element.clear()
    else:
        with gzip.open(path, "rt", encoding="utf8", newline="") as file:
            for row in csv.DictReader(file):
                if row["Id"] in ids:
                    yield row


def blocked():
    """Recover the earlier forum identifiers, including older rows without account hashes."""
    profiles, groups, posts = set(), set(), set()
    for name in ("V3/answers.csv", "V8/archive_credits.csv", "V9/credits.csv", "V10/credits.csv"):
        for row in rows(BASE.parent / name):
            url = row["author_url"]
            profiles.update((url, row.get("last_editor_url")))
            if row.get("author_group"):
                groups.add(row["author_group"])
            post = row.get("post_id", row["post_url"].split("/")[-1])
            posts.add((url.split("/users/")[0], post))
    return profiles, groups, posts


def verify_pool(directory=BASE, sources=None):
    """Audit only the V11P rows in the merged files. Optional sources is the archive root."""
    refs = by_id((r for r in rows(directory / "credits.csv") if r["id"].startswith("V11P")), "id")
    old_profiles, old_groups, posts = blocked()
    records, authors, archives = {}, {}, {}
    for part in ("train", "dev", "public"):
        for row in rows(directory / (part + ".csv")):
            key = row["id"]
            if not key.startswith("V11P"):
                continue
            require(key in refs and key not in records, key)
            records[key] = row
            ref = refs[key]
            url, group = ref["author_url"], ref["author_group"]
            match = re.fullmatch(r"https://([a-z]+)\.stackexchange\.com/users/[0-9]+", url)
            require(match and match[1] in SITES and ref["author"], key)
            require(url not in old_profiles and group not in old_groups, key)
            require(re.fullmatch("[0-9a-f]{64}", group) and partition(group) == part, key)
            require(authors.setdefault(url, group) == group, key)
            site = match[1]
            base = "https://" + site + ".stackexchange.com"
            post = ref["post_id"]
            require(post.isdigit() and (base, post) not in posts, key)
            posts.add((base, post))
            comment = "#comment" in ref["post_url"]
            if comment:
                pattern = re.escape(base) + r"/questions/[0-9]+#comment[0-9]+_" + post
                require(re.fullmatch(pattern, ref["post_url"]) and not ref["history_url"], key)
                require(not ref["last_editor"] and not ref["last_edit"], key)
            else:
                require(ref["post_url"] in (base + "/q/" + post, base + "/a/" + post), key)
                require(ref["history_url"] == base + "/posts/" + post + "/revisions", key)
            editor = ref["last_editor_url"]
            require(bool(editor) == bool(ref["last_editor"]), key)
            if editor:
                require(re.fullmatch(re.escape(base) + r"/users/(?:-1|[0-9]+)", editor), key)
            text = row["text"]
            digest = hashlib.sha256(text.encode()).hexdigest()
            require(text and digest == ref["sha256"] and ref["changes"] == CHANGES, key)
            require(0 <= int(ref["start"]) == int(ref["end"]) - len(text), key)
            # Two distinct Travel snapshots, one for comments and one for main posts.
            xml = site == "coffee" or (site == "travel" and comment)
            license_name = ref["license"]
            require(license_name in ("CC BY-SA 3.0", "CC BY-SA 4.0"), key)
            version = license_name.split()[-1]
            require(ref["license_url"] == "https://creativecommons.org/licenses/by-sa/" + version + "/", key)
            cutoff = "2018-05-02" if xml else "2021-10"
            require("2011-04-09" <= ref["created"] < cutoff and ref["last_edit"] < cutoff, key)
            require(not xml or version == "3.0", key)
            archives.setdefault((site, xml), {})[post] = key

    require(refs.keys() == records.keys() and len(refs) == 560, "Expected one credit per V11P excerpt")
    ordered = sorted(refs, key=lambda k: refs[k]["sha256"])
    for n, key in enumerate(ordered, 1):
        require(key == f"V11P{n:04d}", key)
    if sources:
        for (site, xml), index in archives.items():
            reconstruct(sources, site, xml, index, refs, records, old_profiles)


def reconstruct(sources, site, xml, index, refs, records, old_profiles):
    base = f"https://{site}.stackexchange.com"
    names, groups = {}, {}
    for key in index.values():
        ref = refs[key]
        groups[ref["author_url"]] = ref["author_group"]
        for role in ("author", "last_editor"):
            if ref[role]:
                uid = ref[role + "_url"].split("/")[-1]
                require(names.setdefault(uid, ref[role]) == ref[role], key)
    old = {url.rsplit("/", 1)[-1] for url in old_profiles if url and url.startswith(base + "/users/")}
    matched = set()
    for row in source(sources, site, xml, "Users", names.keys() | old):
        uid = row["Id"]
        url = base + "/users/" + uid
        group = author_group(row.get("AccountId"), url)
        if uid in old:
            require(group not in groups.values(), "Account overlaps a previous author")
        if uid in names:
            require(names[uid] == row["DisplayName"], site + " profile")
            require(url not in groups or groups[url] == group, site + " account")
            matched.add(uid)
    require(matched == names.keys(), site + " missing profiles")

    threads, found = {}, set()
    tables = ["Posts"]
    if any("#comment" in refs[k]["post_url"] for k in index.values()):
        tables.append("Comments")
    for table in tables:
        comment = table == "Comments"
        for row in source(sources, site, xml, table, index):
            post = row["PostId"] if comment else row["Id"]
            key = index[post]
            ref = refs[key]
            if not comment:
                threads[post] = row.get("ParentId") or post
            if comment != ("#comment" in ref["post_url"]):
                continue
            if comment:
                url = base + "/questions/" + threads[post] + "#comment" + row["Id"] + "_" + post
                if ref["post_url"] != url:
                    continue
            else:
                kind = {"1": "q", "2": "a"}[row["PostTypeId"]]
                require(ref["post_url"] == base + "/" + kind + "/" + post, key)
                require(not row.get("CommunityOwnedDate"), key)
            require(ref["created"] == row["CreationDate"], key)
            require(ref["last_edit"] == row.get("LastEditDate", ""), key)
            require(ref["license"] == ("CC BY-SA 3.0" if xml else row["ContentLicense"]), key)
            title = row.get("Title", "") if ref["license"] == "CC BY-SA 3.0" else ""
            require(ref["title_if_supplied_3_0"] == title, key)
            require(ref["author_url"].split("/")[-1] == row["UserId" if comment else "OwnerUserId"], key)
            require(ref["last_editor_url"].split("/")[-1] == row.get("LastEditorUserId", ""), key)
            body = row["Text" if comment else "Body"]
            text = " ".join(html.unescape(re.sub(r"<[^>]*>", "", body)).split())
            require(text[int(ref["start"]):int(ref["end"])] == records[key]["text"], key)
            found.add(key)
    require(found == set(index.values()), site + " missing passages")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--directory", type=Path, default=BASE)
    parser.add_argument("--sources", type=Path, help="Root containing v9/pool and v11/sources")
    args = parser.parse_args()
    verify_pool(args.directory, args.sources)
    print("Verified V11P source reconstruction." if args.sources else "Verified V11P credits.")
