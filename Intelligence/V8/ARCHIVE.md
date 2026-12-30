# Travel Stack Exchange evaluation sample

Keep [archive.csv](archive.csv), [archive_credits.csv](archive_credits.csv) and these notes together. Each of the 127 English excerpts comes from a different public post and profile, 67 questions and 60 answers. Original posting dates range from February 2017 through July 2021. All recorded edits also predate August 2021. The dates and community context support likely human authorship. Authors, editors, distinct identities and transactions cannot be independently authenticated. These writers did not submit messages to Evermind. AI selected the excerpts and supplied all task labels. They need independent review.

## Attribution and reuse

The original authors retain their rights. Each excerpt, including adaptations, is distributed under the license shown in its credit row, [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) for 36 posts or [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) for 91. Preserve the author names, profile and post links, applicable titles, revision links, changes and license information. Maintain share-alike when redistributing adaptations. No endorsement is implied. See [Stack Exchange licensing](https://stackoverflow.com/help/licensing). Credits identify public authors for attribution. The passages avoid direct personal identifiers, but quotations and attribution links make reidentification possible. Do not use credit metadata as model input.

## Selection and limitations

We used the [archived Stack Exchange dump mirrored by Maciej Borkowski](https://github.com/BorkowskiMaciej/TravelStackExchange-data-processing/tree/c504070f3b99c9ae5c11661d8de97f3564a3e9f5/Data). The [mirror notes](https://github.com/BorkowskiMaciej/TravelStackExchange-data-processing/blob/c504070f3b99c9ae5c11661d8de97f3564a3e9f5/README.md) identify the source. We screened for short English passages with price or number expressions and purchase, travel, charge or refund wording. We also selected control cases about rates, offers, plans, reimbursements and other payers. We excluded quoted blocks, community-owned posts, missing author IDs and Travel account and answer IDs used in V3. Every post here follows the January 2017 V3 Travel snapshot. The community and topics recur. A contributor may use multiple accounts, and revision histories may include additional editors.

Selections are continuous sentences or clauses after HTML stripping, entity decoding and whitespace normalization. A clause may describe only one part of a longer post. Labels apply to the retained text. Selection involved judgment and no classifier predictions. This purposive sample overrepresents travel, explicit currencies and past-tense payment phrases. Its prevalence and precision cannot be extrapolated to an app population.

The annotations mark 86 reported expenses and 41 controls. Of the reports, 36 have a single exact amount and item, 25 include an exact amount and item alongside other numbers, and 25 are incomplete, shared, approximate or rate-based. A collective payment with no specified personal share supplies a group total only. The amounts are literal numeric strings without conversion. Eligibility is a research judgment.

## Verification

Run from this directory with CPython 3.11 or later. The offline command checks the ID join, distinct posts and credited profiles, license links, dates and per-excerpt text hashes.

~~~sh
python3 -BS verify_archive.py
~~~

For optional verification against the original text, download the two compressed data files into a temporary location outside the repository. Only public display names and profile IDs are used for author and editor credit. Do not redistribute the raw dumps with the sample.

~~~sh
base=https://raw.githubusercontent.com/BorkowskiMaciej/TravelStackExchange-data-processing/c504070f3b99c9ae5c11661d8de97f3564a3e9f5/Data
tmp=$(mktemp -d)
curl --fail --location "$base/Posts.csv.gz" -o "$tmp/Posts.csv.gz"
curl --fail --location "$base/Users.csv.gz" -o "$tmp/Users.csv.gz"
python3 -BS verify_archive.py --posts "$tmp/Posts.csv.gz" --users "$tmp/Users.csv.gz"
~~~

The verifier checks both compressed file digests, reconstructs the passages by post ID and zero-based half-open Unicode offsets in normalized body text, and checks linked licenses, names and dates. It reproduces the selected excerpts only. It cannot validate the judgments that determined selection or labels.
