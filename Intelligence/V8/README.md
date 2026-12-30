# V8 training, evaluation and offline tools

[Findings and protocol](../../Docs/IntentV8.md) · [Evaluation](../Results/v8_evaluation.json) · [Selection](../Results/v8_validation.json) · [Travel archive and license requirements](ARCHIVE.md)

Use CPython 3.12 at the repository root. Everything below runs on CPU with the standard library. The checkout contains the fitted weights and all vectors needed for evaluation. The model does not access a ledger, call a service, normalize currency or authorize a transaction. The iOS app target does not load this experiment.

## Replay from Git

~~~sh
python3 -BS -m unittest discover -s Intelligence -q
python3 -BS Intelligence/v8_evaluate.py --check --export results-v8
python3 -BS Intelligence/v8_diagnose.py results-v8 --check
python3 -BS Docs/IntentLab/v8_report.py Evermind-Results-V8.html
python3 -BS Docs/IntentLab/selection.py Evermind-Try-V8.html
~~~

Choose a new directory and new HTML filenames. Open the results page to compare datasets and versions. Open the tester in a recent browser with JavaScript and DecompressionStream for local inference on fictional messages. The tester loads multiple research models and is unsuitable for estimating iPhone resource requirements.

The replay validates all archive references and partition boundaries. It compares earlier metrics to the frozen V7 report and fails on changes to applicable prior scores. The independent classifier variants reuse predictions cached in V5 through V8. The new score file stores ID followed by three verified vectors in original independent, V5 retrain and V6 order. See [V7](../V7/README.md) for older inputs.

## Refit the model

~~~sh
python3 -BS Intelligence/v8_data.py
python3 -BS Intelligence/v8_folds.py work-v8 --jobs 3
python3 -BS Intelligence/v8_rank.py ranker --folds work-v8 --check
python3 -BS Intelligence/v8_rank.py spans --check
python3 -BS Intelligence/v8_verify.py verifier --check
python3 -BS Intelligence/v8_verify.py reasons --check
~~~

The preceding commands fit the V8 models without any additional files. The following commands reproduce the development sweep and regenerate the new baseline vectors using the reviewed independent predictor. Set SOURCE to the original submission directory containing predict.py and model_weights.json. The wrapper checks the predictor and original weights against pinned digests before use. To deliberately regenerate artifacts, omit --check.

~~~sh
SOURCE=../evermind-intent-classifier-deliverable
python3 -BS Intelligence/v8_train.py --source "$SOURCE" --check
python3 -BS Intelligence/v8_evaluate.py --source "$SOURCE" --check
~~~

## Inputs and boundaries

| New data | Rows retained | Overlaps removed | Purpose |
| --- | ---: | ---: | --- |
| entities | 489 | 0 | Product names, merchants, payment methods and context |
| actions | 604 | 16 | Completed purchases and confusable actions by the speaker or others |
| amounts | 373 | 7 | Estimates, unit prices, group payments, quantity and missing details |
| dev | 339 | 11 | Development decisions only |
| blind | 420 | 20 | Held-out evaluation only |
| archive | 127 | 0 | Public writing in another domain, evaluation only |

The new training, development and blind messages are English examples independently drafted in separate tasks by AI systems from the same family. They can share style and assumptions. The archive includes attributed public posts selected from a travel community. Excerpt selection and labels are AI judgments. Keep [the credits](archive_credits.csv) and [license notes](ARCHIVE.md) attached to those excerpts. For older material preserve the [V5 terms](../V5/README.md#data-sources) and [V3 notices](../V3/notices.json). Never train on a development or evaluation message. The audit checks canonical text, token sequences, masked amounts and IDs against earlier data and the other new splits. This cannot rule out paraphrases or related authors.

### Candidate generation and joint selection

The V8 span generator starts from the V7 candidate architecture and refits it on 5,871 training expenses. Candidate boundaries must be substrings of this input. The generator offers at most six item phrases, two personal amounts and two bill totals, plus an empty option for each. A single interval can never play both numeric roles. Numbers are strings of digits with optional internal comma or period groups. No divisions, currency assumptions or conversion of spelled-out prices occur.

For the 4,881 earlier expense reports, three temporary generators hold out one fold each. Slot variants and the two sides of a V6B contrast stay together. The other folds also supply lexical counts for each held-out example. For the 990 new payment reports the unchanged V7 generator and earlier counts supply independent candidate scores. No evaluation message contributes vocabulary. The ranker learns from 5,847 examples where exactly one candidate combination matches all reference fields and an alternative exists. All 24 skipped cases remain available to train the generator. The replay drops no evaluation misses.

A conditional log-linear model scores whole combinations using candidate evidence, word associations with item names, phrase boundaries, order and intervening words connecting a payment to a product. The normalized distribution over combinations supplies each selected span's marginal score. The final model can also weight evidence about missing amounts, estimated prices and shared totals. These scores are uncalibrated.

### Verification and model selection

The separate verifier fits 20,725 messages including the 16,620 V6 rows, 1,020 V6B examples, 1,619 V7 examples and the three new V8 training files. It predicts one of no personal payment, review needed or eligible. On 4,950 payments with unknown readiness the loss uses the combined probability of review and eligible. An auxiliary ten-way intent task excludes V6B placeholder labels. A separate model trains on the detailed reasons for 2,385 reported expenses in V7 and V8.

Original intent uses six development views. Expense and eligibility decisions use the three development sets with those labels. Joint field selection compares exact records across four groups of annotated development payments, including the earlier positive examples. For eligibility each incorrect field makes a proposal both a miss and a false positive. Tuning minimizes the largest shortfall below 98% among the mean precision, recall and accuracy over applicable views, then total shortfall, then prefers recall and precision. No test result adjusts settings.

### Reading exports

- **intent.csv** keeps the earlier operating points and the original intent definitions. Binary accuracy includes correct holds. Top-label accuracy uses the original intent classes when available. V6 and V6B share intent predictions. A blank denotes an unavailable measure.
- **recognition.csv** compares recognition and eligibility on all directly labeled views and on both earlier reviewer judgments. The two reviewers rated the same messages.
- **extraction.csv** includes native V7 and V8 results, earlier annotated positive subsets, and controlled comparisons where each purchase route replaces the event gate ahead of the same V8 extraction and eligibility steps. Those scores can depend on older model evidence. Earlier versions cannot generate native fields. The component comparisons remove individual sources of information without retuning thresholds.
- **cases.csv** covers disjoint test and development messages once each. Join on ID for text. N/A means no reference annotation. An empty field on an annotated message is a required absence. Use text import to preserve punctuation and trailing zeros. Values beginning with spreadsheet formula characters receive a leading apostrophe. Predicted intervals are half-open Unicode code point offsets. Exactness compares case-sensitive source strings. Two occurrences of identical text are indistinguishable in the score.

The JSON also includes previous public price targets, all 144 Swift fixtures, per-class statistics, reason confusion, paired changes and illustrative Wilson intervals. The Swift multi-line purchases remain complete-message misses. The public numeric price diagnostic measures copying alone and cannot verify payer or scale. Rows in overlapping aggregates, subgroups, development sets and reviewer views must never be added together.
