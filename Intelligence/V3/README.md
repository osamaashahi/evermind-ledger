# V3 research data and reuse

See the [experiment protocol](../../Docs/IntentV3.md). All intent labels, purchase price spans and source selections here are AI-reviewed suggestions. Public provenance does not verify that a person typed the sentence or actually paid the amount. Do not represent these rows as submissions by Evermind users. Independent annotation is still needed before relying on the scores.

## Evaluation archives

Keep these files, licenses, author credits and original links together. The files contain selected English text with new identifiers, labels, source references and formatting. No endorsement is implied.

- **language.csv** freezes the earlier 800-sentence public diagnostic. It includes 754 [Tatoeba](https://tatoeba.org/en/downloads) English sentences from [ManyThings](https://www.manythings.org/anki/) bilingual snapshots under [CC BY 2.0 France](https://creativecommons.org/licenses/by/2.0/fr/). Every original credit is included. The other 46 are English read-aloud prompts from [Mozilla Common Voice](https://github.com/common-voice/common-voice/blob/a15d5c520200d0369cd9f5adf17fcbb4e54847b7/server/data/en/sentence-collector.txt) under [CC0](Common-Voice-CC0.txt). The English text is unchanged. Of 400 purchases, 52 have prices. The CK account appears on 429 rows. This set was inspected before V3.
- **sentences.csv** contains 35 further Tatoeba sentences from the 2022 detailed English snapshot. Each sentence has original text, an explicit price span and contributor credit. Follow [Tatoeba attribution terms](https://github.com/Tatoeba/tatoeba2/blob/0f5ef70a7aa1169e888a6f474d03cf3d2a36f74c/resources/locales/en/terms-of-use.html#L128). The same writer may also occur in the 800. Both sets are evaluation only.
- **answers.csv** contains 38 short Stack Exchange excerpts, mainly about travel. Punctuation and some currency marks were removed upstream. The amount is the literal surviving span. [Original links, credits, transformations and share-alike terms](STACKEXCHANGE.md) accompany the data. Reuse the excerpts under CC BY-SA 3.0. Never infer the original currency.
- **hardware.csv** includes seven English first-person statements in public documentation, six under CC0 and one under CC BY-SA 4.0. Each row includes the pinned project and license, credit and changes. Retain share-alike for the applicable excerpt.
- **banking.csv** selects 117 nonpurchase messages from [NLU++](https://github.com/PolyAI-LDN/task-specific-datasets/tree/57ec275d8078af65b7731c2a98be812d844a6d6b/nlupp) by [Casanueva, Vulić, Spithourakis and Budzianowski (2022)](https://arxiv.org/abs/2204.13021), under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). We retained text and upstream intent names and added a provisional mapping. Fold and zero-based index identify the original example. This set checks mistaken referrals and cannot measure recall.

Observe the [CLINC150 license](../V2/ATTRIBUTION.md) with the original V2 inputs and derived artifacts.

## Published expense examples

The two CSVs **train.csv** and **heldout.csv** are continuous excerpts from publicly licensed expense projects on GitHub. They include documentation, example inputs in source files, and test strings. These are independently published software examples. They may include AI-assisted writing, copied conventions or invented situations. Neither a repository nor an account is evidence of an individual human author.

We searched for public repositories mentioning expenses and expressions such as “spent”, “natural language”, “lunch”, and “coffee”. We examined candidate text and price spans in project files at pinned commits. We selected English first-person purchases, logging commands and direct expense shorthand. We excluded detectable synthetic collections, bank statements, personal histories, obvious code and UI output, other payers, plans, ambiguous cases and non-English examples. Search terms bias this sample toward common food and transport descriptions. Screening was AI-assisted and imperfect. The filter is a research collection step only. It does not run in Evermind.

Each row records a stable ID, suggested label, unchanged excerpt, first price span, JSON array of price spans, publishing repository and pinned line URL. The spans are literal source substrings. Currency marks can be adjacent to the span. The spans may also include abbreviations or words. These annotations support auditing the price requirement. Only the text and class label are fed to the classifier. We did not test exact amount extraction, total arithmetic or the iOS ledger with these rows.

[Project notices](notices.json) preserves the license for each source revision, including copyright notices and available Apache notices. Retain it with any redistribution of these excerpts and research artifacts. We selected excerpts and added labels, IDs, prices and source metadata. No license is implied for other material in the referenced projects. Each source's own terms apply.

To avoid fitting on held-out wording, we removed matches to prior partitions and these archives using both punctuation-insensitive matching and V2 tokenization after masking numeric strings. This can miss paraphrases, number words, translated phrases and shared templates. A separate [exclusion register](excluded_price_variants.csv) records links and text digests for an inspected subset of otherwise suitable price variants, matched to retained IDs. These exclusions enter neither training nor evaluation.

A publishing account contributes at most 25 messages. An account is held out when the SHA-256 of its case-folded name interpreted as an integer is divisible by ten. All projects for one account stay together. Separate accounts can still share a contributor.

## Synthetic comparison

**pairs.csv** holds newly AI-written fictional contrasts. Each pair has one priced purchase (P) and one associated alternative (N). Selection removes a whole pair if either side collides with another partition. Each pair stays in training. No test example was used as a prompt for generating a price variant. The authors used the same model family and had project context. The synthetic data should never be counted as human submissions or as copies from public sources.

## Reproduce offline

Run from the checkout root with Python 3.11 or newer. The training command fits eight candidates and can use one to four worker processes. It reads no evaluation text. Use the audit separately to check all partition boundaries before fitting.

~~~sh
python3 -B -S Intelligence/v3_data.py
python3 -B -S -m unittest discover -s Intelligence -v
python3 -B -S Intelligence/v3_train.py --jobs 4 --check
python3 -B -S Intelligence/v3_evaluate.py --check
~~~

Omit the check flag only when intentionally writing new results. The SHA-pinned citations are for manual inspection. The local audit checks structure, attribution coverage, exact spans in excerpts and disjoint partitions. It never fetches a remote source.
