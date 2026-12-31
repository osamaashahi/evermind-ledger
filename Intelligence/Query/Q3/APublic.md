# Public human-written spending questions

[Public.tsv](Public.tsv) contains all 150 English messages labeled `spending_history` in CLINC150. Each starts a separate chat. The source has no linked follow-ups. Crowd workers responded to scenarios or paraphrased seed phrases according to the [authors' description](https://github.com/clinc/oos-eval/blob/828f8093932c8fe6ca7936c3d2e52903b1c523de/README.md#faqs). The messages are human-authored examples. The fixture ledger, date and expected Evermind operations are synthetic. The query annotations received AI review only. They do not establish what the original respondents intended.

## Attribution and changes

The source is [An Evaluation Dataset for Intent Classification and Out-of-Scope Prediction](https://aclanthology.org/D19-1131/), Stefan Larson, Anish Mahendran, Joseph J. Peper, Christopher Clarke, Andrew Lee, Parker Hill, Jonathan K. Kummerfeld, Kevin Leach, Michael A. Laurenzano, Lingjia Tang and Jason Mars (EMNLP-IJCNLP 2019). Credit to Clinc and the authors. The [upstream license](https://github.com/clinc/oos-eval/blob/828f8093932c8fe6ca7936c3d2e52903b1c523de/LICENSE) is [Creative Commons Attribution 3.0 Unported](https://creativecommons.org/licenses/by/3.0/). Preserve this credit and license notice with extracts. No endorsement is implied.

Evermind selected the complete intent from [data_full.json](https://github.com/clinc/oos-eval/blob/828f8093932c8fe6ca7936c3d2e52903b1c523de/data/data_full.json), changed the file format, added IDs and assigned labels. Each English message is unchanged, including spelling errors. [trace.tsv](trace.tsv) gives the upstream split, zero-based position, SHA-256 of the original UTF-8 message, prior Evermind V2 ID if present and a primary annotation decision. The source SHA-256 is `36923c3705a59e08fe9c3883d8bc2dd966ef93e22cb78ac41171782a698d56e0`.

Run `python3 -BS verify_public.py` in this folder to verify the two extracts and the per-row digests. Pass a local copy of the pinned original file as the sole argument to verify source completeness and exact equality. All 100 train, 20 validation and 30 test questions are evaluation inputs here.

## Prior exposure

The [earlier intent experiment](../../V2/ATTRIBUTION.md) used 92 of these messages to train and 29 to test the distinct intent label `question`. The purchase model lineage reused historical training data. Of the 29 remaining messages, 28 require clarification under the rules below. None of the 150 normalized messages was found in the Q1 or Q2 query training, validation or benchmark sets. Report this public diagnostic separately from private or freshly held-out evaluation. It measures neither purchase detection nor customer-level reliability. The original contributors may overlap across splits.

## Annotation guide

The seed calendar is Thursday, June 18, 2026. An explicit date range has an inclusive start and exclusive end. Calendar conventions follow the existing documented retrieval rules. Weeks start on Monday. “Past” and “last” weeks or months mean complete prior calendar units. Rolling days include the capture day. A day a specific number of weeks ago means that one day. Bare month names use the capture year. Future periods, including the upcoming weekend, need clarification. Unspecified dates mean all time. Vague terms like “recently” and “lately” need a date range.

The fixture contains literal item labels. A label such as “food” retrieves only receipts explicitly logged as “food”. There is no category expansion. Dining phrases and singular and plural labels are distinct. The only fixture currency is US dollars. A spending amount asks for a total. Requests for history or purchases ask for a list. A request for the ratio of spending to income, a budget judgment, a merchant or account filter, time of day, quantity, rate or an unanchored comparison needs clarification. Statements lacking a quantitative request also need clarification. Each classification is fixed before replay.

There are 54 totals, two lists, one comparison and 93 requests for clarification. The latter include 43 vague time windows, 22 missing comparison standards, eight merchant filters, five statements, four income or budget requests, three unclear requests, three time-of-day filters, two future dates, two account filters and one unit or rate request. A single primary reason is recorded per turn. Score answer precision and recall on their appropriate denominators. A route that always asks for clarification would score 62% exact turns and zero answer recall.
