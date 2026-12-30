# First-person project writing in V12

The V12D rows are 54 selected English excerpts from 52 public project READMEs on GitHub. File histories place the last edits to these README snapshots between February 2013 and August 2022. Dates and first-person project context support likely human authorship. We cannot authenticate writers, purchases or prices. The passages were volunteered as public documentation. They were never submitted as Evermind transactions.

| Split | Owner groups | Messages | Reported expenses | Personal amounts | Eligible purchases |
| --- | ---: | ---: | ---: | ---: | ---: |
| Training | 27 | 27 | 22 | 14 | 8 |
| Development | 8 | 9 | 9 | 8 | 6 |
| Public test | 17 | 18 | 17 | 14 | 10 |
| Total | 52 | 54 | 48 | 36 | 24 |

Selection targeted personal purchases with explicit prices. We searched licensed project documentation for spending phrases such as “I bought”, “I paid”, and “cost me”, then read short passages containing nearby numbers. The sample also includes estimates, quantities, model identifiers, per-unit rates, payment by another person and costs that were only discussed. The large share of hardware and software projects, the scarcity of non-expenses and the selection of clauses from longer narratives limit generalization. Only eight qualifying purchases landed in training. This subset cannot establish how often a model will make mistakes on everyday expense messages. All labels are AI judgments.

## Attribution and reuse

Keep [credits.csv](credits.csv) and [writing_notices.json](writing_notices.json) with the V12D excerpts and derived annotations. The credit row identifies the repository owner, immutable source snapshot, history, upstream license and recorded last editor when an account was available. An owner or editor is a grouping and attribution aid. Neither establishes who wrote a particular sentence. The repository key appears in the title field. Each corresponding notice retains the upstream license text and copyright information. Respect the license and notices at each revision. The 54 excerpts include 42 MIT, eight Apache-2.0, two BSD-2-Clause and two CC0-1.0 passages. No endorsement is implied.

Each excerpt is a contiguous selection in a README after removing Markdown link targets, stripping asterisks and backticks, unescaping dollar signs and normalizing whitespace. Start and end are zero-based, half-open Unicode character offsets into this normalized document. The last edit field records the README's most recent file commit at the time of collection. Creation dates were not inferred. We added IDs, source references and annotations. Some excerpts isolate a single item or price from a longer discussion and lose that context.

The owner key is the SHA-256 digest of the literal prefix `github-owner:` followed by the case-folded owner. The first eight hexadecimal digits, interpreted as an integer modulo 100, assign training below 65, development at 65 through 79 and test otherwise. Owner groups and known last-editor accounts stay within one split. We excluded repository owners and known editors matching V3's GitHub training, held-out and hardware owner lists. We checked text, token and masked-number signatures against earlier versions and the other V12 source. Aliases, uncredited coauthors and shared discussion topics can persist. Credit fields stay out of model features.

## Reproduction

The offline checker verifies credit joins, assignments, excerpt hashes and links. The optional download checks repository snapshots, extracted text and licenses against the notices. Run from the repository root. The download directory must be new.

~~~sh
python3 -BS Intelligence/V12/verify_writing.py
tmp=$(mktemp -d)
python3 -BS Intelligence/V12/verify_writing.py --download "$tmp/writing"
python3 -BS Intelligence/V12/verify_writing.py --sources "$tmp/writing"
~~~
