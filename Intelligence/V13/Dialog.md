# V13 community conversation and personal writing

The V13D rows combine **50 typed chat excerpts** from the [public Chef IRC log archive](https://github.com/chef-boneyard/irc_log_archives/tree/5f4c5a6918376c74e1af12182d6e83b3caf3fdeb) and **38 personal blog excerpts** from [pinned sources](dialog_credits.csv). Chat timestamps run from January 2012 through July 2014. Blog filenames give dates from February 2009 through August 2022. Some blog files were imported or revised later. Dates and context suggest human authorship. We cannot verify authors, prices or payments. All new task labels are provisional AI annotations.

| Source | Contributor groups | Messages | Expense events | Personal amounts | Eligible |
| --- | ---: | ---: | ---: | ---: | ---: |
| IRC chat | 37 | 50 | 22 | 6 | 2 |
| Personal writing | 15 | 38 | 34 | 27 | 16 |
| Total | 52 | 88 | 56 | 33 | 18 |

| Partition | Contributor groups | Messages | Expense events | Personal amounts | Eligible |
| --- | ---: | ---: | ---: | ---: | ---: |
| Train | 39 | 73 | 49 | 29 | 15 |
| Development | 7 | 9 | 2 | 1 | 1 |
| Public test | 6 | 6 | 5 | 3 | 2 |

## Selection and limits

We searched for explicit prices and first-person purchase language. We retained expense reports, missing information, estimates, per-unit prices and similar wording about offers, questions, intentions and sales. Posts include personal travel expense notes, technology purchases and everyday items. We excluded earlier exact, token and number-masked matches. We excluded project owners from V3 and V12 and discarded posts where site themes or content exclusions made the root license unsuitable. No model predictions drove selection.

The IRC examples mainly test when to ask or hold. Both eligible chat purchases occur outside the test split. One travel writer contributes 16 training passages, including 10 of 15 eligible training purchases in this subset. Some entries are short clauses from longer lists or reports. Context can change the intended item, price or payer. This collection cannot establish generalization to other users or a typical expense mix. It contains no verified Evermind submissions.

The group key is a SHA-256 digest of a prefix and the case-folded contributor identifier. IRC uses the prefix `chef-irc:` and the posted handle with trailing underscores removed. Blog posts use `github-owner:` and the repository owner. The first eight hex digits as an integer modulo 100 assign train below 65, development from 65 through 79 and public test otherwise. Aliases can persist. Different speakers in a shared chat room may discuss the same event across partitions. Keep attribution fields out of the model.

## Attribution and changes

Keep [per-excerpt credits](dialog_credits.csv) and [repository notices and license text](dialog_notices.json) with these excerpts and annotations. Retain the source and license links, attribution, changes and applicable share-alike terms when sharing adaptations. The 50 IRC excerpts and one blog excerpt are under [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/). One blog excerpt is under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). The remaining 36 have MIT notices. Original contributors retain their rights. No endorsement is implied.

The author field identifies a public IRC handle or blog repository owner for attribution. Each credit links to a specific file revision. The source date is the chat timestamp date or blog filename date. The line field gives the one-based IRC line, or zero for a blog. Start and end are zero-based, half-open character offsets within the untouched chat message body or normalized blog document. Normalization retains Markdown link labels, removes HTML tags, decodes entities, strips presentation marks and escape characters, and joins whitespace. We added IDs and annotations.

## Verification

From the repository root, run `python3 -BS Intelligence/V13/verify_dialog.py`. For an additional snapshot check, create a local folder containing a subfolder per repository, replacing its slash with two hyphens. Place each credited path and license file at the recorded revision inside that subfolder, preserving paths and bytes. Run `python3 -BS Intelligence/V13/verify_dialog.py --sources /path/to/snapshots` to check the file digests, license text and exact reconstruction of each excerpt.
