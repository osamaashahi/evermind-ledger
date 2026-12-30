"""Check Seasoned Advice attribution and optionally reconstruct every retained excerpt."""
import argparse
import hashlib
from pathlib import Path
import re
import sys

if __name__ == "__main__":
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from V8.verify_archive import by_id, rows, require
from V9.verify_sources import author_group
from v9_data import partition

SITE = "https://cooking.stackexchange.com"
SOURCE = ("https://raw.githubusercontent.com/NickiSchicki/Data_Network_Effects_MA_Abgabe/"
          "cad9cf00332c2d314e91c0820a01f231856a014c/experiments_v4/data/prepared/llm/"
          "cooking.stackexchange.com/documents.parquet")
DIGEST = "54fafedd6d631b6bb1833795becd4c03262ca60b0c724e8d6c0c6d3d54fa739c"
CHANGE = ("Archive removed code blocks and HTML, decoded entities and collapsed whitespace. "
          "Evermind selected a contiguous excerpt and added provisional labels.")


def verify_forum(root, snapshot=None):
    refs = by_id(rows(root/"forum_credits.csv"), "id")
    texts, lookup = {}, {}
    for part in ("train", "dev", "public"):
        for row in rows(root/(part+".csv")):
            key = row["id"]
            if not key.startswith("V13F"):
                continue
            require(key in refs and key not in texts, key)
            text = texts[key] = row["text"]
            ref = refs[key]
            kind, ident = ref["source"], ref["source_id"]
            require(kind in ("post", "comment") and re.fullmatch("[1-9][0-9]*", ident), key)
            source = (kind, int(ident))
            require(source not in lookup and ref["snapshot"] == SOURCE, key)
            lookup[source] = key
            comment = kind == "comment"
            require(ref["post_url"] == SITE+("/posts/comments/" if comment else "/q/")+ident, key)
            require(ref["history_url"] == ("" if comment else SITE+"/posts/"+ident+"/revisions"), key)
            author = re.fullmatch(re.escape(SITE)+r"/users/([1-9][0-9]*)", ref["author_url"])
            require(author and ref["author"] == "Seasoned Advice user " + author[1], key)
            group = author_group("", ref["author_url"])
            require(group == ref["author_group"] and partition(group) == part, key)
            require("2011-04-09" <= ref["created"] < "2022-11-01", key)
            version = "3.0" if ref["created"] < "2018-05-02" else "4.0"
            require(ref["license_at_creation"] == "CC BY-SA " + version, key)
            require(ref["license_url"] == f"https://creativecommons.org/licenses/by-sa/{version}/", key)
            require(ref["changes"] == CHANGE, key)
            require(hashlib.sha256(text.encode()).hexdigest() == ref["sha256"], key)
            require(0 <= int(ref["start"]) == int(ref["end"]) - len(text), key)
    require(texts and texts.keys() == refs.keys(), "Expected one V13F credit per passage")
    if snapshot is not None:
        reconstruct(snapshot, texts, refs, lookup)


# Minimal decoder for this checksummed snapshot only. Restrict input to the
# original bytes before decoding. General Parquet files are unsupported.
def _little(stream, count):
    return int.from_bytes(stream.read(count), "little")


def _varint(stream):
    value = 0
    for shift in range(0, 70, 7):
        byte = stream.read(1)[0]
        value |= (byte & 127) << shift
        if byte < 128:
            return value
    raise ValueError("Oversized integer")


def _compact(stream, kind=12):
    """Read the subset of Thrift Compact used by the footer and page headers."""
    if kind == 12:
        field, values = 0, {}
        while True:
            byte = stream.read(1)[0]
            if not byte:
                return values
            field = field + (byte >> 4) if byte >= 16 else _compact(stream, 4)
            values[field] = _compact(stream, byte & 15)
    if kind in (1, 2):
        return kind == 1
    if kind in (4, 5, 6):
        number = _varint(stream)
        return (number >> 1) ^ -(number & 1)
    if kind == 8:
        return stream.read(_varint(stream))
    if kind == 9:
        header = stream.read(1)[0]
        size = header >> 4 if header < 240 else _varint(stream)
        return [_compact(stream, header & 15) for _ in range(size)]
    raise ValueError("Unsupported metadata type")


def _page(stream, packed, size):
    """Decode one raw Snappy page, including overlapping copies."""
    from io import BytesIO

    src = BytesIO(stream.read(packed))
    require(_varint(src) == size, "Unexpected page length")
    result = bytearray()
    while len(result) < size:
        tag = src.read(1)[0]
        kind, length = tag & 3, tag >> 2
        if kind == 0:
            if length >= 60:
                length = _little(src, length - 59)
            result.extend(src.read(length + 1))
            continue
        if kind == 1:
            distance = ((length & 56) << 5) + _little(src, 1)
            length = (length & 7) + 4
        else:
            distance = _little(src, 2 if kind == 2 else 4)
            length += 1
        start = len(result) - distance
        require(0 <= start < len(result), "Bad page offset")
        chunk = result[start:start + length]
        result.extend((chunk*((length + distance - 1)//distance))[:length])
    require(len(result) == size, "Corrupt page")
    return BytesIO(result)


def _literal(page, kind, count):
    from struct import iter_unpack

    if kind == 2:
        return [number for (number,) in iter_unpack("<q", page.read(count*8))]
    require(kind == 6, "Expected a text column")
    return [page.read(_little(page, 4)).decode("utf8") for _ in range(count)]


def _references(page, dictionary, count):
    width = _little(page, 1)
    mask = (1 << width) - 1
    out = []
    while len(out) < count:
        run = _varint(page)
        if run & 1:
            for _ in range(run >> 1):
                bits = _little(page, width)
                for _ in range(8):
                    out.append(dictionary[bits & mask])
                    bits >>= width
        else:
            out.extend([dictionary[_little(page, (width+7)//8)]] * (run >> 1))
    return out[:count]


def _column(stream, metadata):
    require(metadata[4] == 1, "Expected Snappy compression")
    stream.seek(metadata.get(11, metadata[9]))
    out, dictionary = [], []
    while len(out) < metadata[5]:
        header = _compact(stream)
        page = _page(stream, header[3], header[2])
        if header[1] == 2:
            dictionary = _literal(page, metadata[1], header[7][1])
            continue
        require(header[1] == 0, "Unexpected page type")
        count, encoding = header[5][1], header[5][2]
        # Each column is flat and all values are present.
        page.read(_little(page, 4))
        if encoding == 0:
            out.extend(_literal(page, metadata[1], count))
        else:
            require(encoding == 8, "Unexpected data encoding")
            out.extend(_references(page, dictionary, count))
    require(len(out) == metadata[5], "Unexpected column length")
    return out


def _documents(path):
    with path.open("rb") as stream:
        require(hashlib.file_digest(stream, "sha256").hexdigest() == DIGEST, "Wrong document snapshot")
        stream.seek(-8, 2)
        size = _little(stream, 4)
        stream.seek(-8-size, 2)
        footer = _compact(stream)
        require(footer[3] == 188974, "Unexpected source row count")
        for group in footer[4]:
            columns = [column[3] for column in group[1][:5]]
            require([c[3][0] for c in columns] == [b"author_id", b"created", b"source", b"source_id", b"text"],
                    "Unexpected column order")
            yield from zip(*(_column(stream, c) for c in columns), strict=True)


def reconstruct(snapshot, texts, refs, lookup):
    import html

    found = {}
    for author, created, kind, ident, text in _documents(snapshot/"documents.parquet"):
        key = lookup.get((kind, ident))
        if key:
            ref = refs[key]
            require(key not in found and ref["created"] == created, key)
            require(ref["author_url"] == SITE+"/users/"+str(author), key)
            require(text[int(ref["start"]):int(ref["end"])] == texts[key], key)
            found[key] = text
    require(found.keys() == refs.keys(), "Missing forum sources")
    titles = snapshot/"cooking.csv"
    with titles.open("rb") as stream:
        require(hashlib.file_digest(stream, "sha256").hexdigest() ==
                "e8c2facf84cd8de9f559d2818e1ee70177e3fa24b0afbd956312d384d72b6240", "Wrong title snapshot")
    matched = {}
    for row in rows(titles):
        key = lookup.get(("post", int(row["id"])))
        if key:
            text = " ".join(html.unescape(re.sub(r"<[^>]+>", " ", row["content"])).split())
            if text == found[key]:
                matched[key] = row["title"]
    for key, ref in refs.items():
        require(ref["title_if_matched"] == matched.get(key, ""), key)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--snapshot", type=Path)
    parser.add_argument("--directory", type=Path, default=Path(__file__).resolve().parent)
    args = parser.parse_args()
    verify_forum(args.directory, args.snapshot)
    print("Seasoned Advice source reconstruction passed." if args.snapshot else "Seasoned Advice credits passed.")
