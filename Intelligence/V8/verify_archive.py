"""Verify credit coverage and optionally reconstruct excerpts from pinned public CSVs."""
import argparse
import csv
import gzip
import hashlib
import html
from pathlib import Path
import re

BASE = Path(__file__).resolve().parent
SITE = 'https://travel.stackexchange.com'
DIGESTS = {
    'Posts': '10d448cb83e7b3325d7304c5d6fc4c1eedc33eab3a1110e3c35d2b36d4a639cb',
    'Users': 'c1aa7a688bf9d9f7e764908f036e7d6a8e2c8ed8099cc0c55c513ef0d79f2d8c',
}


def require(ok, message):
    if not ok:
        raise ValueError(message)


def rows(path):
    with path.open(encoding='utf8', newline='') as f:
        yield from csv.DictReader(f)


def source(path, table, ids):
    with path.open('rb') as f:
        require(hashlib.file_digest(f, 'sha256').hexdigest() == DIGESTS[table],
                f'Expected the pinned {table} snapshot')
    with gzip.open(path, 'rt', encoding='utf8', newline='') as f:
        for row in csv.DictReader(f):
            if row['Id'] in ids:
                yield row


def by_id(records, key):
    index = {}
    for row in records:
        value = row[key]
        require(value and value not in index, f'Duplicate or missing {key}')
        index[value] = row
    return index


def verify(directory, posts=None, users=None):
    records = by_id(rows(directory / 'archive.csv'), 'id')
    credits = by_id(rows(directory / 'archive_credits.csv'), 'id')
    require(records and records.keys() == credits.keys(), 'Expected one credit per ID')
    by_id(credits.values(), 'author_url')
    by_id(credits.values(), 'sha256')
    post_index = by_id(credits.values(), 'post_id')
    names = {}
    for key, ref in credits.items():
        for role in ('author', 'last_editor'):
            if role == 'last_editor' and not ref[role + '_url']:
                require(not ref[role], key)
                continue
            link = ref[role + '_url']
            uid = link.rsplit('/', 1)[-1]
            require(link == SITE + '/users/' + uid and ref[role], key)
            require(names.setdefault(uid, ref[role]) == ref[role], key)
        text = records[key]['text']
        require(hashlib.sha256(text.encode()).hexdigest() == ref['sha256'], key)
        require(0 <= int(ref['start']) == int(ref['end']) - len(text), key)
        license = ref['license']
        require(license in ('CC BY-SA 3.0', 'CC BY-SA 4.0'), key)
        require(ref['license_url'] == 'https://creativecommons.org/licenses/by-sa/'
                + license.split()[-1] + '/', key)
        require(ref['history_url'] == SITE + '/posts/' + ref['post_id'] + '/revisions', key)
        require('2017-02' <= ref['created'] < '2021-08' and ref['last_edit'] < '2021-08', key)
    if posts:
        found = set()
        for row in source(posts, 'Posts', post_index):
            ref = post_index[row['Id']]
            key = ref['id']
            require(row['PostTypeId'] in ('1', '2') and not row['CommunityOwnedDate'], key)
            category = 'q' if row['PostTypeId'] == '1' else 'a'
            require(ref['post_url'] == f"{SITE}/{category}/{row['Id']}", key)
            require(ref['created'] == row['CreationDate'] and ref['last_edit'] == row['LastEditDate'], key)
            require(ref['license'] == row['ContentLicense'], key)
            if ref["license"] == "CC BY-SA 3.0":
                require(ref["title_if_supplied_3_0"] == row["Title"], key)
            require(ref['author_url'].rsplit('/', 1)[-1] == row['OwnerUserId'], key)
            require(ref['last_editor_url'].rsplit('/', 1)[-1] == row['LastEditorUserId'], key)
            text = ' '.join(html.unescape(re.sub(r'<[^>]*>', '', row['Body'])).split())
            require(text[int(ref['start']):int(ref['end'])] == records[key]['text'], key)
            found.add(key)
        require(found == records.keys(), 'Missing posts')
    if users:
        observed = {r['Id']: r['DisplayName'] for r in source(users, 'Users', names)}
        require(observed == names, 'Display name mismatch')
    print(f'{len(records)} linked excerpts. Source checks for posts={bool(posts)}, credits={bool(users)}.')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--directory', type=Path, default=BASE, help='Directory with the paired CSV files')
    parser.add_argument('--posts', type=Path, help='Path to pinned Posts.csv.gz')
    parser.add_argument('--users', type=Path, help='Path to pinned Users.csv.gz')
    args = parser.parse_args()
    verify(args.directory, args.posts, args.users)
