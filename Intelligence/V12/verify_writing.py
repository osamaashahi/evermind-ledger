"""Audit V12D contributions and optionally reconstruct them from pinned README files."""
import argparse
import csv
from hashlib import sha256
import json
from pathlib import Path
import re
from urllib.parse import quote
from urllib.request import urlopen

BASE = Path(__file__).resolve().parent
CHANGES = "README excerpt, link labels retained, presentation marks stripped, whitespace normalized, ID and AI labels added"


def digest(text):
    return sha256(text.encode()).hexdigest()


def group(owner):
    return digest("github-owner:" + owner.casefold())


def normalize(text):
    text = re.sub(r"\[([^\]]+)\]\([^)]*\)", r"\1", text)
    text = text.replace("\\$", "$")
    return " ".join(text.replace("*", "").replace("`", "").split())


def table(directory, name):
    with (directory / (name + ".csv")).open(encoding="utf8", newline="") as f:
        return [r for r in csv.DictReader(f) if r["id"].startswith("V12D")]


def fetch(directory, target):
    records = json.loads((directory / "writing_notices.json").read_text())
    for repo, source in records.items():
        folder = target / repo.replace("/", "--")
        folder.mkdir(parents=True, exist_ok=True)
        for name in (source["document"], source["license_path"], *source["notices"]):
            if not re.fullmatch(r"[\w. -]+", name) or name in (".", ".."):
                raise ValueError("Expected a root file")
            url = "https://raw.githubusercontent.com/" + repo + "/" + source["ref"] + "/" + quote(name)
            with urlopen(url, timeout=45) as response:
                (folder / name).write_bytes(response.read())


def verify_writing(directory=BASE, sources=None):
    records = json.loads((directory / "writing_notices.json").read_text())
    credits = table(directory, "credits")
    index = {r["id"]: r for r in credits}
    if len(credits) != len(index) or not index:
        raise ValueError("Missing or repeated writing credit")
    seen, assignments = set(), {}
    for part in ("train", "dev", "public"):
        for row in table(directory, part):
            key, text = row["id"], row["text"]
            credit = index.pop(key)
            repo = credit["title_if_supplied_3_0"]
            m = records[repo]
            seen.add(repo)
            owner = repo.split("/")[0]
            url = "https://github.com/" + repo
            link = url + "/blob/" + m["ref"] + "/"
            g = group(owner)
            n = int(g[:8], 16) % 100
            start, end = int(credit["start"]), int(credit["end"])
            if not (
                re.fullmatch(r"[a-zA-Z0-9_.-]+/[a-zA-Z0-9_.-]+", repo)
                and re.fullmatch("[0-9a-f]{40}", m["ref"])
                and credit["author"] == owner and credit["author_url"] == "https://github.com/" + owner
                and credit["author_group"] == g
                and credit["last_editor"] == m["editor"]
                and credit["last_editor_url"] == ("https://github.com/" + m["editor"] if m["editor"] else "")
                and credit["post_url"] == link + m["document"]
                and credit["post_id"] == repo + ":" + str(start)
                and credit["history_url"] == url + "/commits/" + m["ref"] + "/" + m["document"]
                and credit["license_url"] == link + m["license_path"]
                and credit["license"] == m["license"] and m["license_text"]
                and "2000" < credit["last_edit"] == m["last_readme_edit"] < "2022-11"
                and credit["changes"] == CHANGES and digest(text) == credit["sha256"]
                and 0 <= start == end - len(text)
                and part == ("train" if n < 65 else "dev" if n < 80 else "public")
            ):
                raise ValueError("Bad source or split at " + key)
            for account in (owner, m["editor"]):
                if account and assignments.setdefault(account.casefold(), part) != part:
                    raise ValueError("Cross-split account at " + key)
            if sources:
                path = sources / repo.replace("/", "--")
                raw = (path / m["document"]).read_bytes()
                if (sha256(raw).hexdigest() != m["source_sha256"]
                        or normalize(raw.decode("utf8"))[start:end] != text
                        or (path / m["license_path"]).read_bytes().decode("utf8") != m["license_text"]):
                    raise ValueError("Source mismatch at " + key)
                for name, notice in m["notices"].items():
                    if (path / name).read_text(encoding="utf8") != notice:
                        raise ValueError("Missing notice at " + key)
    if index or seen != records.keys():
        raise ValueError("Unused source or credit")
    return dict(messages=len(credits), repositories=len(seen))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sources", type=Path)
    parser.add_argument("--download", type=Path, help="Populate an empty directory and check every file")
    args = parser.parse_args()
    if args.download:
        args.download.mkdir(parents=True, exist_ok=False)
        fetch(BASE, args.download)
    print(verify_writing(BASE, args.download or args.sources))
