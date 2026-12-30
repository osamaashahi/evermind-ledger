"""Verify V10P attribution and optionally reconstruct excerpts from pinned CSV and XML files."""
import argparse
import hashlib
import html
from pathlib import Path
import re
import sys
import xml.etree.ElementTree as ET

if __name__ == '__main__':
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from V8.verify_archive import by_id, require, rows
from V9.verify_sources import CHANGES, author_group, source as csv_source

BASE = Path(__file__).resolve().parent

PREFIXES = {'interpersonal': 'project_data_interpersonal.stackexchange.com_', 'bitcoin': 'data_bitcoin_'}
DIGESTS = {
    'data_bitcoin_Comments.xml':
        '8ebdccbc039e80e3e0d98a5df84bec61337273fdadefaf3957e6b5f39411fce1',
    'data_bitcoin_Posts.xml':
        '293a6f73a1510d73b17e412650d710956ec4a6117672a9d496eb9ee66fdba42d',
    'data_bitcoin_Users.xml':
        'd142d3588ca301180f2bd33bd0e1c7efed91ce064d58222ad09ac6128ee566e3',
    'project_data_interpersonal.stackexchange.com_Comments.xml':
        '47a8b982346d59897a55f7219754904c68448d91bd1608b31d00e615d80112cd',
    'project_data_interpersonal.stackexchange.com_Posts.xml':
        '7a4e8ff3785cca4e8d183eaadd44428a69599f5ed337477caa5b595e3c22ddc8',
    'project_data_interpersonal.stackexchange.com_Users.xml':
        '4cadffefadb8416bfe3818b9c1270c4a5971b87e239541313ab2d6b8c21ce534',
}


def source(directory, site, table, ids):
    if site not in PREFIXES:
        yield from csv_source(directory / 'v9', site, table, ids)
        return
    filename = PREFIXES[site] + table + '.xml'
    path = directory / 'v10' / 'pool' / filename
    field = 'PostId' if table == 'Comments' else 'Id'
    with path.open('rb') as f:
        require(hashlib.file_digest(f, 'sha256').hexdigest() == DIGESTS[filename], filename)
    with path.open('rb') as f:
        for _, element in ET.iterparse(f, events=('end',)):
            if element.tag == 'row' and element.get(field) in ids:
                yield element.attrib.copy()
            element.clear()


def verify_pool(directory, sources=None):
    """Validate public credits and, optionally, reconstruct text from pinned snapshots."""
    refs = by_id((r for r in rows(directory / 'credits.csv') if r['id'].startswith('V10P')), 'id')
    records = {}
    partitions = {}
    for part in ('train', 'dev', 'public'):
        for record in rows(directory / (part + '.csv')):
            key = record['id']
            if not key.startswith('V10P'):
                continue
            require(key not in records, key)
            records[key] = record
            require(key in refs, key)
            group = refs[key]['author_group']
            require(re.fullmatch('[0-9a-f]{64}', group), key)
            require(partitions.setdefault(group, part) == part, 'Author group crosses splits')
    require(refs and refs.keys() == records.keys(), 'Expected one credit per excerpt')
    selected = {}
    names = {}
    groups = {}
    hashed = set()
    for key, ref in refs.items():
        match = re.fullmatch(r'https://([a-z]+)\.stackexchange\.com/users/\d+', ref['author_url'])
        require(match, key)
        site = match[1]
        require(site in ('beer', 'bicycles', 'lifehacks', *PREFIXES), key)
        base = 'https://' + site + '.stackexchange.com'
        url = ref['author_url']
        require(groups.setdefault(url, ref['author_group']) == ref['author_group'], key)
        for role in ('author', 'last_editor'):
            link = ref[role + '_url']
            if role == 'last_editor' and not link:
                require(not ref[role], key)
                continue
            uid = link.rsplit('/', 1)[-1]
            require(link == base + '/users/' + uid and ref[role], key)
            require(names.setdefault((site, uid), ref[role]) == ref[role], key)
        post = ref['post_id']
        require(post.isdigit() and (site, post) not in selected, key)
        selected[site, post] = key
        if '#comment' in ref['post_url']:
            require(re.fullmatch(re.escape(base) + r'/questions/\d+#comment\d+_' + post,
                                 ref['post_url']) and not ref['history_url'], key)
            require(not ref['last_editor'] and not ref['last_edit'], key)
        else:
            require(ref['post_url'] in (base + '/q/' + post, base + '/a/' + post), key)
            require(ref['history_url'] == base + '/posts/' + post + '/revisions', key)
        text = records[key]['text']
        digest = hashlib.sha256(text.encode()).hexdigest()
        require(digest not in hashed and digest == ref['sha256'], key)
        hashed.add(digest)
        require(0 <= int(ref['start']) == int(ref['end']) - len(text), key)
        license = ref['license']
        require(license in ('CC BY-SA 3.0', 'CC BY-SA 4.0'), key)
        require(ref['license_url'] == 'https://creativecommons.org/licenses/by-sa/'
                + license.split()[-1] + '/', key)
        # Older XML dumps lack a license column. All selected material
        # predates the May 2018 change and follows the 2011 transition.
        if site in PREFIXES:
            start, end = '2011-04-09', '2018-05-02'
            require(license == 'CC BY-SA 3.0', key)
        else:
            start, end = '2010', '2021'
        require(start <= ref['created'] < end and ref['last_edit'] < end, key)
        require(ref['changes'] == CHANGES, key)
    if sources:
        reconstruct(sources, selected, refs, records, names, groups)


def reconstruct(sources, selected, refs, records, names, groups):
    found = set()
    for site in sorted({s for s, _ in selected}):
        base = 'https://' + site + '.stackexchange.com'
        expected = {uid: name for (s, uid), name in names.items() if s == site}
        actual = {}
        for user in source(sources, site, 'Users', expected):
            uid = user['Id']
            actual[uid] = user['DisplayName']
            url = base + '/users/' + uid
            if url in groups:
                require(author_group(user.get('AccountId'), url) == groups[url], 'Author group mismatch')
        require(actual == expected, site + ' profiles')
        threads = {}
        posts = {p for s, p in selected if s == site}
        for table in ('Posts', 'Comments'):
            comment = table == 'Comments'
            for row in source(sources, site, table, posts):
                post = row['PostId'] if comment else row['Id']
                key = selected[site, post]
                ref = refs[key]
                if not comment:
                    threads[post] = row.get('ParentId') or post
                if comment != ('#comment' in ref['post_url']):
                    continue
                if comment:
                    url = base + '/questions/' + threads[post] + '#comment' + row['Id'] + '_' + post
                    if ref['post_url'] != url:
                        continue
                else:
                    kind = {'1': 'q', '2': 'a'}[row['PostTypeId']]
                    require(ref['post_url'] == base + '/' + kind + '/' + post, key)
                    require(not row.get('CommunityOwnedDate'), key)
                require(ref['created'] == row['CreationDate'], key)
                require(ref['last_edit'] == row.get('LastEditDate', ''), key)
                require(ref['license'] == ('CC BY-SA 3.0' if site in PREFIXES else row['ContentLicense']), key)
                title = row.get('Title', '') if ref['license'] == 'CC BY-SA 3.0' else ''
                require(ref['title_if_supplied_3_0'] == title, key)
                require(ref['author_url'].rsplit('/', 1)[-1] ==
                        row['UserId' if comment else 'OwnerUserId'], key)
                require(ref['last_editor_url'].rsplit('/', 1)[-1] ==
                        row.get('LastEditorUserId', ''), key)
                body = row['Text' if comment else 'Body']
                text = ' '.join(html.unescape(re.sub(r'<[^>]*>', '', body)).split())
                require(text[int(ref['start']):int(ref['end'])] == records[key]['text'], key)
                found.add(key)
    require(found == refs.keys(), 'Missing sources')


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--directory', type=Path, default=BASE)
    parser.add_argument('--sources', type=Path, help='Directory containing v9/pool CSVs and v10/pool XML files')
    args = parser.parse_args()
    verify_pool(args.directory, args.sources)
    print('Verified V10P public credits.' if not args.sources else 'Verified V10P credits and original sources.')
