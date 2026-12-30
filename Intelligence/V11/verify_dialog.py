"""Validate V11D Changelog speaker groups and optionally reconstruct from pinned transcripts."""

import argparse
import csv
from hashlib import sha256
from pathlib import Path
import re

BASE = Path(__file__).resolve().parent
SOURCE = "https://github.com/thechangelog/transcripts"
REV = "44a0e16c5919d332e05de481919fbfca90a2c90b"
NOTICE = "Contiguous transcript excerpt, ID and AI labels added. Copyright Changelog Media LLC."


def digest(text):
    return sha256(text.encode("utf-8")).hexdigest()


def rows(path):
    with path.open(encoding="utf-8", newline="") as f:
        for row in csv.DictReader(f):
            if row["id"].startswith("V11D"):
                yield row


def verify_dialog(base=BASE, sources=None):
    """Accept the merged public files or the V11D subset, with a transcript root if available."""
    examples, credits, episodes, groups = {}, {}, {}, {}
    for split in ("train", "dev", "public"):
        for row in rows(base / (split + ".csv")):
            key = row["id"]
            if key in examples:
                raise ValueError(f"Repeated V11D example {key}")
            examples[key] = (split, row["text"])
    files, spans = {}, {}
    for c in rows(base / "credits.csv"):
        key = c["id"]
        if key in credits or key not in examples:
            raise ValueError(f"Unexpected V11D credit {key}")
        credits[key] = c
        split, text = examples[key]
        match = re.fullmatch(r"([a-z0-9-]+/[a-z0-9-]+\.md)#L([1-9][0-9]*)", c["post_id"])
        if not match or c["post_id"].startswith(("bigtent/", "news/")):
            raise ValueError(f"Unexpected transcript location {key}")
        path, line = match[1], int(match[2])
        group = digest("thechangelog/transcripts:" + c["author"].casefold())
        n = int(group[:8], 16) % 100
        start, end = int(c["start"]), int(c["end"])
        if not (
            c["author"] and c["author_url"] == "https://changelog.com"
            and c["author_group"] == group
            and c["post_url"] == f"{SOURCE}/blob/{REV}/{path}#L{line}"
            and c["history_url"] == f"{SOURCE}/commits/{REV}/{path}"
            and c["license"] == "CC BY-SA 4.0"
            and c["license_url"] == "https://creativecommons.org/licenses/by-sa/4.0/"
            and c["changes"] == NOTICE and c["sha256"] == digest(text)
            and 0 <= start == end - len(text)
            and split == ("train" if n < 65 else "dev" if n < 80 else "public")
            and episodes.setdefault(path, split) == groups.setdefault(group, split) == split
        ):
            raise ValueError(f"Bad credit or partition {key}")
        used = spans.setdefault(c["post_id"], [])
        if any(start < right and left < end for left, right in used):
            raise ValueError(f"Overlapping transcript passages {key}")
        used.append((start, end))
        if sources:
            if path not in files:
                files[path] = (sources / path).read_text(encoding="utf-8").splitlines()
            lines = files[path]
            if len(lines) < line or lines[line - 1][start:end] != text:
                raise ValueError(f"Text mismatch {key}")
            for source_line in reversed(lines[:line]):
                speaker = re.match(r"\*\*(.+?):\*\*", source_line)
                if speaker:
                    if speaker[1].strip() != c["author"]:
                        raise ValueError(f"Speaker mismatch {key}")
                    break
            else:
                raise ValueError(f"Missing speaker {key}")
    if credits.keys() != examples.keys() or not examples:
        raise ValueError("Missing V11D credit or no transcript examples")
    return {"excerpts": len(examples), "speaker_groups": len(groups), "episodes": len(episodes)}


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sources", type=Path, help="Extracted Changelog transcript snapshot")
    print(verify_dialog(sources=parser.parse_args().sources))
