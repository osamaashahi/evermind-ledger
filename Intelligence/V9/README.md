# V9 public training and evaluation data

Keep [train.csv](train.csv), [dev.csv](dev.csv) and [public.csv](public.csv) with [credits.csv](credits.csv) when sharing. Each public excerpt or adaptation is licensed under the [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) or [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) license identified in its credit row. Retain the author, links, applicable titles, revisions where available, changes and license information. Preserve share-alike terms on adaptations. Rights remain with the original authors. No endorsement is implied. See [Stack Exchange licensing](https://stackoverflow.com/help/licensing).

## Provenance

We used archived questions and answers from [Travel](https://github.com/BorkowskiMaciej/TravelStackExchange-data-processing/tree/c504070f3b99c9ae5c11661d8de97f3564a3e9f5/Data) and questions, answers and comments from [Bicycles, Lifehacks and Beer, Wine & Spirits](https://github.com/AntoniKedzierski/StackExchange-Analysis-Python/tree/58a5a3e430716f72098d86e49ce549c739627e3f/data). The Travel posts and recorded edits predate August 2021. The other three snapshots predate 2021. Dates, public profiles and community context support likely human authorship. Identity, authenticity and transactions are unverified. These authors did not submit entries to Evermind.

AI selected passages containing payment language, prices, amounts, plans and controls, excluding quoted blocks, community-owned posts and unidentified contributors. Each excerpt is a continuous clause or sentence after HTML removal, entity decoding and whitespace normalization. Source offsets are zero-based and half-open. Comments link directly to the thread and lack public revision histories. Public attribution can identify contributors. Use credit metadata only for attribution and auditing.

AI annotations reflect only the excerpt. A second AI reviewed a sample of training labels. These provisional judgments need independent human review. Neither the sampling distribution nor the prevalence of purchases is representative of app use. The separate [blind.csv](blind.csv) contains AI-authored English examples from a writer without access to earlier benchmarks or models.

## Split

Group by the network account where available, falling back to profile URL. Compute SHA-256 of UTF-8 V9/ followed by this identifier. Take the first eight hex digits as an integer modulo 100. Values below 65 train, 65 through 79 tune, the rest test. Each source post contributes at most once. Connected threads, editors and unidentified alternate accounts can recur. Five candidates linked to previous public profiles were excluded. Check text against all earlier inputs and within V9 using the V5 canonical and masked signatures. Preserve the held-out partition as published.
