"""Audit V12P Arqade excerpts and optionally reconstruct every retained passage."""
import argparse
import hashlib
import html
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET
from zipfile import ZipFile

if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from V8.verify_archive import by_id, require, rows
from V9.verify_sources import CHANGES, author_group
from v9_data import partition

BASE = Path(__file__).resolve().parent
SITE = "https://gaming.stackexchange.com"
DIGESTS = {
    "data_Posts.zip": "5b4fed10a9619d3133e7dbc36fdedb07dc20301f1dee6ce3f06ac25dc2738df7",
    "data_Comments.zip": "7f65902f07231304e1ebffc218df2db13cd262e3fc5f052bf4eb53ef5b29fd13",
}


def source(path, table, ids):
    filename = "data_" + table + ".zip"
    archive = path / filename
    with archive.open("rb") as f:
        require(hashlib.file_digest(f, "sha256").hexdigest() == DIGESTS[filename], filename)
    with ZipFile(archive) as z, z.open(table + ".xml") as f:
        for line in f:
            match = re.search(rb'<row Id="([0-9]+)"', line)
            if match and match[1].decode() in ids:
                yield ET.fromstring(line).attrib


def verify_pool(directory=BASE, sources=None):
    refs = by_id((r for r in rows(directory / "credits.csv") if r["id"].startswith("V12P")), "id")
    records, posts, comments = {}, {}, {}
    for part in ("train", "dev", "public"):
        for row in rows(directory / (part + ".csv")):
            key = row["id"]
            if not key.startswith("V12P"):
                continue
            require(key in refs and key not in records, key)
            records[key] = row["text"]
            ref = refs[key]
            post = ref["post_id"]
            require(post.isdigit() and post not in posts, key)
            posts[post] = key
            for name in ("author", "last_editor"):
                url = ref[name + "_url"]
                if name == "last_editor" and not url:
                    require(not ref[name], key)
                    continue
                match = re.fullmatch(re.escape(SITE) + r"/users/(-1|[0-9]+)", url)
                require(match and ref[name] == "Arqade user " + match[1], key)
            group = author_group("", ref["author_url"])
            require(group == ref["author_group"] and partition(group) == part, key)
            require("2012" <= ref["created"] < "2022" and ref["last_edit"] < "2022", key)
            require(ref["changes"] == CHANGES, key)
            require(hashlib.sha256(row["text"].encode()).hexdigest() == ref["sha256"], key)
            require(0 <= int(ref["start"]) == int(ref["end"]) - len(row["text"]), key)
            require(ref["license"] in ("CC BY-SA 3.0", "CC BY-SA 4.0"), key)
            version = ref["license"].split()[-1]
            require(ref["license_url"] == f"https://creativecommons.org/licenses/by-sa/{version}/", key)
            if "#comment" in ref["post_url"]:
                match = re.fullmatch(re.escape(SITE) + r"/questions/[0-9]+#comment([0-9]+)_" + post, ref["post_url"])
                require(match and not ref["history_url"] and not ref["last_editor"], key)
                comments[match[1]] = key
            else:
                require(ref["post_url"] in (SITE+"/q/"+post, SITE+"/a/"+post), key)
                require(ref["history_url"] == SITE+"/posts/"+post+"/revisions", key)
    require(records and records.keys() == refs.keys(), "Expected one credit per V12P excerpt")
    if not sources:
        return
    roots, checked = {}, set()
    for table, index in (("Posts", posts), ("Comments", comments)):
        for src in source(sources, table, index):
            key = index[src["Id"]]
            ref = refs[key]
            post = ref["post_id"]
            if table == "Posts":
                roots[post] = src.get("ParentId", post)
                if "#comment" in ref["post_url"]:
                    continue
                kind = {"1":"q", "2":"a"}[src["PostTypeId"]]
                require(ref["post_url"] == f"{SITE}/{kind}/{post}", key)
                require(not src.get("CommunityOwnedDate"), key)
            else:
                require(src["PostId"] == post, key)
                require(ref["post_url"] == SITE+"/questions/"+roots[post]+"#comment"+src["Id"]+"_"+post, key)
            uid = src.get("UserId") or src.get("OwnerUserId")
            require(ref["author_url"] == SITE+"/users/"+uid, key)
            require(ref["last_editor_url"].split("/")[-1] == src.get("LastEditorUserId", ""), key)
            require(ref["created"] == src["CreationDate"] and ref["last_edit"] == src.get("LastEditDate", ""), key)
            license_name = (src["ContentLicense"] if table == "Posts" else
                            "CC BY-SA 3.0" if src["CreationDate"] < "2018-05-02" else "CC BY-SA 4.0")
            require(ref["license"] == license_name, key)
            title = src.get("Title", "") if ref["license"] == "CC BY-SA 3.0" else ""
            require(ref["title_if_supplied_3_0"] == title, key)
            text = " ".join(html.unescape(re.sub(r"<[^>]*>", "", src.get("Body", src.get("Text")))).split())
            require(text[int(ref["start"]):int(ref["end"])] == records[key], key)
            checked.add(key)
    require(checked == records.keys(), "Missing source passages")


if __name__ == "__main__":
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--directory", type=Path, default=BASE)
    p.add_argument("--sources", type=Path)
    args = p.parse_args()
    verify_pool(args.directory, args.sources)
    print("Verified Arqade sources." if args.sources else "Verified Arqade credits.")
