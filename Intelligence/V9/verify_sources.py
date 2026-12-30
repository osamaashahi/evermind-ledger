"""Check attribution for public Stack Exchange excerpts, optionally from pinned CSVs."""
import argparse
import hashlib
import html
from pathlib import Path
import re
import sys

if __name__ == '__main__':
    sys.path.insert(0, str(Path(__file__).resolve().parents[1]))

from V8.verify_archive import by_id, require, rows, source as travel_source

BASE = Path(__file__).resolve().parent
DIGESTS = {
    'data_beer_Comments.csv': 'c21d8ec62ea531de4dfdbfa21828d7c952bd438c54d2ba8284dc4c7a27b18ec5',
    'data_beer_Posts.csv': '4d95a7f35ea19e4c8882cb96b2a1fb28f6c255fb36076a20d382e1bc068be4ff',
    'data_beer_Users.csv': 'ae05b860b4a5df4dbc9a935e8f01bf7c4280642d1c725fadde29ebf730713068',
    'data_bicycles_Comments.csv': '4d5547080e018bb9209d5e71a699c7ef78eb46cb3091032b21b96391a4bb4349',
    'data_bicycles_Posts.csv': '06587c15a8a3080030ca3965c2307a36f37fa0424f59867535e5de5e9777cc49',
    'data_bicycles_Users.csv': '6dbee6dded6e1b3efebd86db7ef7e1ea1b074382801fa3ec57d4716551a47a83',
    'data_lifehacks_Comments.csv': '9c5302f00d67bad73c7fc6ed6fa8a6aeebaf2a2ea7215955cb64c90b1a31ffca',
    'data_lifehacks_Posts.csv': 'a2fc1ab19ff02a6e7ef32428d63ffa7ee2a1eb1a0ead7943d8f05288d80c65d2',
    'data_lifehacks_Users.csv': '4b0f5e017d30f260cfa3613b9b0a4d911e6f5f91ee62f1be611307297105dcad',
}
CHANGES = 'Excerpt, HTML removed, entities decoded, whitespace normalized, ID and AI labels added'


def source(directory, site, table, ids):
    if site == 'travel':
        path = directory / 'people' / (table + '.csv.gz')
        yield from travel_source(path, table, ids)
        return
    filename = f'data_{site}_{table}.csv'
    path = directory / 'pool' / filename
    with path.open('rb') as f:
        digest = hashlib.file_digest(f, 'sha256').hexdigest()
    require(digest == DIGESTS[filename], filename)
    field = 'PostId' if table == 'Comments' else 'Id'
    for row in rows(path):
        if row[field] in ids:
            yield row


def author_group(account, url):
    return hashlib.sha256(('V9/' + (account or url)).encode()).hexdigest()


def verify(directory, sources=None):
    """Validate public credits and, optionally, reconstruct text from pinned snapshots."""
    refs = by_id(rows(directory / 'credits.csv'), 'id')
    records = {}
    partitions = {}
    for part in ('train', 'dev', 'public'):
        for record in rows(directory / (part + '.csv')):
            key = record['id']
            if not key.startswith(('V9P', 'V9T')):
                continue
            require(key not in records, key)
            records[key] = record
            group = refs[key]['author_group']
            require(re.fullmatch('[0-9a-f]{64}', group), key)
            require(partitions.setdefault(group, part) == part, 'Author group crosses splits')
    require(refs and refs.keys() == records.keys(), 'Expected one credit per excerpt')
    selected = {}
    names = {}
    groups = {}
    hashed = set()
    for key, ref in refs.items():
        site = ref['author_url'].split('/')[2].split('.')[0]
        allowed = ('travel',) if key.startswith('V9T') else ('beer', 'bicycles', 'lifehacks')
        require(site in allowed, key)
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
            require(site != 'travel', key)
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
        start, end = ('2011-06', '2021-08') if site == 'travel' else ('2010', '2021')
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
                require(author_group(user['AccountId'], url) == groups[url], 'Author group mismatch')
        require(actual == expected, site + ' profiles')
        threads = {}
        posts = {p for s, p in selected if s == site}
        tables = ('Posts',) if site == 'travel' else ('Posts', 'Comments')
        for table in tables:
            comment = table == 'Comments'
            for row in source(sources, site, table, posts):
                post = row['PostId'] if comment else row['Id']
                key = selected[site, post]
                ref = refs[key]
                if not comment:
                    threads[post] = row['ParentId'] or post
                if comment != ('#comment' in ref['post_url']):
                    continue
                if comment:
                    url = base + '/questions/' + threads[post] + '#comment' + row['Id'] + '_' + post
                    if ref['post_url'] != url:
                        continue
                else:
                    kind = {'1': 'q', '2': 'a'}[row['PostTypeId']]
                    require(ref['post_url'] == base + '/' + kind + '/' + post, key)
                    require(not row['CommunityOwnedDate'], key)
                require(ref['created'] == row['CreationDate'], key)
                require(ref['last_edit'] == row.get('LastEditDate', ''), key)
                require(ref['license'] == row['ContentLicense'], key)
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
    parser.add_argument('--sources', type=Path, help='Directory containing people/ and pool/ CSVs')
    args = parser.parse_args()
    verify(args.directory, args.sources)
    print('Verified V9 public credits.' if not args.sources else 'Verified V9 credits and original sources.')
