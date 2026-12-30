"""Audit V13D public chat and blog excerpt credits and optional source snapshots."""
import csv
from hashlib import sha256
import html
import json
from pathlib import Path
import re
from urllib.parse import quote

CHAT = "chef-boneyard/irc_log_archives"
REF = "5f4c5a6918376c74e1af12182d6e83b3caf3fdeb"
CHANGE = "Contiguous excerpt, ID and provisional AI annotations added"
BLOG = CHANGE + ", markup and escapes removed and whitespace normalized"


def digest(value):
    return sha256(value.encode("utf8")).hexdigest()


def clean(text):
    text = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", text)
    text = html.unescape(re.sub(r"<[^>]+>", " ", text))
    return " ".join(text.replace("\\$", "$").replace("*", "").replace("~", "").replace("\\", "").split())


def group(chat, name):
    key = name.casefold()
    if chat:
        key = key.rstrip("_")
    return digest(("chef-irc:" if chat else "github-owner:") + key)


def rows(root, name):
    with (root / (name + ".csv")).open(encoding="utf8", newline="") as f:
        return [r for r in csv.DictReader(f) if r["id"].startswith("V13D")]


def verify_dialog(root, sources=None):
    root = Path(root)
    notices = json.loads((root / "dialog_notices.json").read_text(encoding="utf8"))
    credits = rows(root, "dialog_credits")
    by_id = {r["id"]: r for r in credits}
    if not by_id or len(by_id) != len(credits):
        raise ValueError("Missing or duplicate V13D credit")
    seen, used = set(), set()
    for part in ("train", "dev", "public"):
        for r in rows(root, part):
            key, text = r["id"], r["text"]
            c = by_id.pop(key)
            repo = c["repository"]
            ref = c["revision"]
            name = c["author"]
            path = c["document"]
            chat = repo == CHAT
            a, b, line = (int(c[k]) for k in ("start", "end", "line"))
            g = group(chat, name)
            n = int(g[:8], 16) % 100
            base = "https://github.com/" + repo
            url = base + "/blob/" + ref + "/"
            suffix = "#L" + str(line) if line else ""
            notice = notices[repo]
            used.add(repo)
            if not (
                re.fullmatch(r"[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+", repo)
                and re.fullmatch("[0-9a-f]{40}", ref)
                and not path.startswith("/") and ".." not in Path(path).parts
                and name and (chat or name == repo.split("/")[0])
                and (not chat or ref == REF and line > 0 and c["license"] == "CC-BY-SA-4.0")
                and notice["revision"] == ref and notice["license"] == c["license"]
                and notice["license_text"] and url + notice["license_path"] == c["license_url"]
                and c["post_url"] == url + quote(path) + suffix
                and c["changes"] == (CHANGE if chat else BLOG)
                and c["author_group"] == g and c["sha256"] == digest(text)
                and 0 <= a == b - len(text) and (repo, path, line, a, b) not in seen
                and part == ("train" if n < 65 else "dev" if n < 80 else "public")
            ):
                raise ValueError("Unexpected source or partition at " + key)
            seen.add((repo, path, line, a, b))
            if sources:
                directory = Path(sources) / repo.replace("/", "--")
                raw = (directory / path).read_bytes()
                body = raw.decode("utf8", errors="replace")
                if chat:
                    body = body.splitlines()[line-1]
                    marker = "] " + name + ": "
                    if marker not in body:
                        raise ValueError("IRC speaker mismatch")
                    body = body.split(marker, 1)[1]
                else:
                    body = clean(body)
                if (sha256(raw).hexdigest() != c["source_sha256"] or text != body[a:b]
                        or (directory / notice["license_path"]).read_bytes().decode() != notice["license_text"]):
                    raise ValueError("Changed snapshot at " + key)
    if by_id or used != notices.keys():
        raise ValueError("Unused credit or license")
    return len(credits)


if __name__ == "__main__":
    import argparse
    p = argparse.ArgumentParser()
    p.add_argument("--sources", type=Path)
    print(verify_dialog(Path(__file__).resolve().parent, p.parse_args().sources))
