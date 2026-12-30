# Arqade expense passages

The V12P identifiers in train.csv, dev.csv and public.csv refer to short English passages from [Arqade](https://gaming.stackexchange.com/), the Gaming Stack Exchange. Keep each passage together with its corresponding row in [credits.csv](credits.csv), which identifies its author by linked public profile ID, source post or comment, applicable title, revision history when available, license, dates and changes. Original contributors retain their rights. No endorsement is implied.

## Selection

We searched a [pinned public archive](https://github.com/Rahul-Pargi/IR_Project01/tree/b18f4b1ec3c0c7b57673590e35b50b4636f37af4/data) containing posts and comments. We screened for English first-person purchase language, numeric amounts and prices and reviewed candidate passages without model scores. We favored personal purchases of games, accessories, subscriptions and digital goods. We set aside identifiable purchases made with fictional in-game money. The sample also includes questions, offers, expenses paid by someone else, sale proceeds and uncertain totals that could be mistaken for completed payments. The collection filters are for source discovery only and do not run in the product.

The 78 retained passages come from 42 questions, 14 answers and 22 comments written between February 2012 and June 2021. Each passage is a contiguous selection after tag removal, entity decoding and whitespace normalization. Some short excerpts omit a second price, purchase or later clause in the surrounding source. Provisional AI annotations refer to the retained message, and the isolated wording may not convey the complete original context. Offsets in credits.csv are zero-based, half-open Unicode character positions in the normalized post or comment body.

| Split | Profiles | Messages | Expense events | Explicit personal amounts | Eligible purchases |
| --- | ---: | ---: | ---: | ---: | ---: |
| Training | 45 | 46 | 31 | 25 | 21 |
| Development | 15 | 15 | 9 | 5 | 3 |
| Public test | 17 | 17 | 8 | 5 | 4 |
| Total | 77 | 78 | 48 | 35 | 28 |

The dates and context suggest likely human authorship. We cannot verify authorship or actual payments. These are public forum messages chosen for price language. The purchase share and product mix do not estimate ordinary app traffic. In particular, the test has only four eligible purchases, so a single changed outcome moves recall by 25 percentage points.

## Attribution and reuse

The archive supplies site-specific user IDs and omits the profile table. The author and editor labels in credits.csv identify Arqade accounts by ID using links to their original profiles. They are descriptions of the IDs, with no claim about names. A last editor of −1 denotes Stack Exchange’s Community account. Questions and answers link to their revision pages. Comments link directly to the thread and have no separate revision page. Preserve profile and post links, notices of changes, attributions, license links and share-alike conditions.

Each excerpt and adaptation carries its own [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) or [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) license. There are 66 and 12 passages respectively. For questions and answers we retained the archive's ContentLicense value. The comments snapshot lacks that field. Following [Stack Exchange's licensing schedule](https://stackoverflow.com/help/licensing), 19 comments predating 2 May 2018 were assigned 3.0 and three later comments 4.0. No retained comment was posted on the transition date.

The V9 grouping function uses the Arqade profile URL as its fallback when a network account ID is unavailable. The resulting digest assigns each profile to a single training, development or test partition using the same 65/15/20 rule as V9. Ordered IDs reflect text digest order. We screened for collisions with prior examples using canonical wording, tokens and number-masked text. No profile is shared across this collection's partitions. The absence of network account IDs prevents checking whether a profile represents someone who also contributed under another name or on another site. Editors and topics can recur.

## Verification

The offline verifier checks identifiers, grouping, dates, attribution links, licenses and text digests. Optional verification against the pinned ZIP files checks both archive digests and re-extracts each passage, profile ID, post or comment link and associated metadata. The archives contain unrelated public posts. Keep the ZIP files outside the repository.

~~~sh
python3 -BS Intelligence/V12/verify_pool.py
tmp=$(mktemp -d)
base=https://raw.githubusercontent.com/Rahul-Pargi/IR_Project01/b18f4b1ec3c0c7b57673590e35b50b4636f37af4/data
for table in Posts Comments
do
  curl --fail --location "$base/$table.zip" -o "$tmp/data_$table.zip"
done
python3 -BS Intelligence/V12/verify_pool.py --sources "$tmp"
~~~
