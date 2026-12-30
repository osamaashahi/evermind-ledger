# V6 training and evaluation

[Findings and frozen protocol](../../Docs/IntentV6.md) · [All comparisons](../Results/v6_evaluation.json) · [Development selection](../Results/v6_validation.json)

Use Python 3.11 or later at the repository root. The reference run used CPython 3.12.14 on Linux CPU. The models, evaluation and lab require no third-party Python packages. None of these commands uses a personal ledger, Apple Intelligence or remote inference.

## Replay from Git

~~~sh
python3 -BS Intelligence/v6_data.py
python3 -BS -m unittest discover -s Intelligence -q
python3 -BS Intelligence/v6_evaluate.py --check --review decisions.csv --summary metrics.csv --recognition recognition.csv
~~~

Use new CSV filenames. The replay scores all messages with the local models. For the independent architecture it reads the saved prediction vectors in [V5](../Results/v5_scores.jsonl) and [V6](../Results/v6_scores.jsonl). Each V6 line contains the row ID and the new ten scores. For newly collected messages it also includes the original and V5 retrained scores. All vectors use the same [intent order](recipe.json). The report checks all nine earlier classifiers on every applicable prior dataset.

The decision CSV has one row per test message and omits the text. The last six columns describe reported expenses and eligibility for verification. The two new expected labels are blank on earlier tests. Separate ratings on earlier examples are in [reviews.csv](reviews.csv). The metrics CSV covers each of the ten classifiers in 28 views, including overlapping subsets and four development sets. Undefined rates are blank. Do not add overlapping views together. Read the new tasks separately under `layers` and `earlierReviews` in the JSON.

## Refit from the original submission

The reviewed trainer and original weights from the user-supplied independent archive remain outside this checkout. Point SOURCE at the directory containing train.py, predict.py and model_weights.json. See [V5](../V5/README.md) for regenerating earlier models. The isolated subprocess wrapper checks the source files before running them. The three-seed fit takes several minutes.

~~~sh
SOURCE=../evermind-intent-classifier-deliverable
python3 -BS Intelligence/v6_fit.py lexical --check
python3 -BS Intelligence/v6_fit.py heads --check
python3 -BS Intelligence/v6_fit.py multiview --source "$SOURCE" --check
python3 -BS Intelligence/v6_train.py --source "$SOURCE" --check
python3 -BS Intelligence/v6_evaluate.py --source "$SOURCE" --check
python3 -BS Docs/IntentLab/v4.py --v6 --independent-weights "$SOURCE/model_weights.json" Evermind-Intent-V6.html
~~~

The offline HTML embeds all ten classifiers and the aggregate results. Open it in a browser and enter fictional English messages. The two new decisions are estimates. A single numeric span does not establish a price, scale or currency. There is no code here to parse or write a payment. The browser comparison loads all the experimental models together and is unsuitable for estimating iPhone memory or latency.

## Corpus

Preserve [V5 attribution and public data restrictions](../V5/README.md#data-sources) and [license notices](../V3/notices.json). Start with all 12,332 V4B messages and 3,092 V5 specialist examples, including classes previously excluded from that five-label fit. Add only the training files below. All new messages and the extra ratings were written by AI. Writers were isolated by task but share a model family. They are not evidence of human performance.

| File | Purpose | Kept | Overlaps removed |
| --- | --- | ---: | ---: |
| blind.csv | New test | 437 | 13 |
| dev.csv | New development data | 344 | 6 |
| reports.csv | Conversational reports, contextual clauses and indirect payments | 495 | 5 |
| entries.csv | Compact entries and dictation | 346 | 14 |
| dialogue.csv | Payer, time and price contrasts | 355 | 5 |

The previous splits take priority, followed by the files in table order. The [audit](../v6_data.py) rejects duplicate IDs and matches on canonical text, model tokens or numeric masking followed by canonicalization. Semantic overlap remains possible. The separate tasks use real intent examples and explicit labels, never a hard-coded item or currency list.

- **Original intent.** Preserve the [existing labels](../../Docs/IntentResearch.md), including unresolved amounts and unclear purchases. Of 16,620 training rows, 7,076 have purchase as the original intent.
- **Expense occurrence.** Earlier purchase examples are positive. Earlier nonpurchase intents except clarify are negative. A separate AI review annotated the 1,674 distinct clarify rows or original seed families. Of these 1,508 report an actual payment even though details are unclear. Carry those annotations to each slot substitution. Training contains 9,019 event positives overall.
- **Eligibility for verification.** The reviewer labeled a random sample of 1,340 prior purchase rows or families with one numeral span. A total of 1,303 were considered eligible. The remaining older purchases have no readiness supervision. Never impute them as negative. The readiness loss uses 1,875 positive, 2,194 incomplete expense and 7,601 non-event examples. The 4,950 unknowns still train the other two tasks. Annotations use the first variant's text hash to guard against accidental mismatches. The [annotations](annotations.csv) are separate from the original labels.
- **Retrospective audit.** Two additional AI reviewers independently labeled 1,277 shuffled messages with only the text and task definitions. The four groups are the Mac fixtures and the V4, V4B and V5 blind samples. The reviewers did not receive the original categories or classifier outputs. The two sets of ratings are excluded from fitting and selection. Keep both even on disagreements.

## Fit and selection

The lexical model repeats independent training messages and uses feature dropout. The multi-view model uses the independent trainer with three seeds. The new sparse model uses word order, learned common context, capitalization, subwords and positions relative to numeric spans. It has ten softmax outputs and two binary logistic outputs. The losses share a feature map and have separate weights. There is no learned hidden layer. Training uses ten shuffled passes, feature dropout, averaging over the final five passes and partial supervision. Non-events have weight 0.2 in the readiness loss.

The ten-way comparison pools three V6 components and two previous fits. Test quarter-step weights on the simplex with arithmetic and log pooling, dropping duplicate single-model configurations. The 135 candidates each use 95 cutoffs between 0.05 and 0.99, inclusive. For each metric, average the four development rates equally. Rank by worst shortfall from 98%, total shortfall, higher recall and higher precision. Exact ties keep the first cutoff. The event and readiness decisions use only the separately labeled new development data to select blends and cutoffs. Only a recognized expense with one eligible number span can pass the readiness threshold. This constraint never overrides the original benchmark prediction.

## V6B evidence follow-up and compact tester

V6B changes only the last decision. The first results informed the follow-up hypothesis, so the new 381 messages are the comparison to use. [Development selection](../Results/v6b_validation.json) kept V6. The extra model stored in [evidence.json](evidence.json) is the best nonzero challenger. [Follow-up evaluation](../Results/v6b_evaluation.json) includes its results alongside the incumbent. The `intent` table also compares all ten original-task models on the 381 new cases.

~~~sh
python3 -BS Intelligence/v6b_evaluate.py --check --review comparison.csv
python3 -BS Docs/IntentLab/evidence.py Try-V6.html
~~~

The compact tester embeds only components in use. It decompresses them locally in a modern browser that supports DecompressionStream. It requires no submission ZIP. For a full refit or regeneration of the score snapshot, set SOURCE as above.

~~~sh
python3 -BS Intelligence/v6b.py --source "$SOURCE" --check
python3 -BS Intelligence/v6b_evaluate.py --source "$SOURCE" --check
~~~

A new writer supplied 400 test messages. The duplicate screens dropped 19 before training. Two separate writing tasks produced 515 pairs with one eligible and one ineligible payment each. Screening kept 254 of 255 pairs about estimates, rates and incomplete prices in exact.csv, then 256 of 260 about shares, unknown referents and mixed actions in role.csv. No pair is split. Priority goes to previous data, then the new test, then the two training files. All additions are synthetic.

The logistic evidence classifier uses 7,365 earlier examples with an eligibility annotation and one candidate number, plus 1,020 new examples. It repeats new pairs twice per pass. Twelve passes with feature dropout average the final six sets of weights. The model can only affect readiness after expense recognition and the single-number condition. The follow-up reused the original 344 development messages for selection. The CSV compares both decisions on the two new samples and the 1,277 re-reviewed cases. The two earlier ratings remain separate. No review or test examples participated in fitting.
