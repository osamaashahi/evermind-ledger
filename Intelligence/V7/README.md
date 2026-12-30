# V7 transaction extraction

[Findings and pre-training protocol](../../Docs/IntentV7.md) · [Development selection](../Results/v7_validation.json) · [Evaluation](../Results/v7_evaluation.json)

Use CPython 3.12 from the repository root. No packages, cloud services, Apple hardware or personal ledger are needed. The research files never enter the app target.

## Replay the frozen experiment

~~~sh
python3 -BS -m unittest discover -s Intelligence -q
python3 -BS Intelligence/v7_evaluate.py --check --export results-v7
python3 -BS Intelligence/v7_diagnose.py results-v7 --check
python3 -BS Docs/IntentLab/transactions_report.py Evermind-Results-V7.html
python3 -BS Docs/IntentLab/extraction.py Evermind-Try-V7.html
~~~

Use a new output directory and new HTML filenames. Open Evermind-Results-V7.html to compare models and datasets. Open the standalone tester in a modern browser supporting DecompressionStream. Try invented English messages. The tester embeds multiple research models, runs locally and never writes a ledger. It does not measure iPhone inference speed or memory use.

The replay validates the disjoint partitions and the previous intent and eligibility results. The independent architecture uses saved prediction vectors from V5, V6, V6B and V7. To regenerate the new vectors, extract the original independent submission and add `--source "$SOURCE"` to the evaluation command. The wrapper checks the reviewed predictor and original weights before use.

## Train again

~~~sh
SOURCE=../evermind-intent-classifier-deliverable
python3 -BS Intelligence/v7_data.py
python3 -BS Intelligence/v7_fit.py --check
python3 -BS Intelligence/v7_train.py --source "$SOURCE" --check
python3 -BS Intelligence/v7_evaluate.py --source "$SOURCE" --check
~~~

The first command after setting SOURCE validates all partitions. The second fits the V7 models with the standard library alone. The third selects thresholds and blends on development examples using the reviewed predictor from the independent submission for the existing V6 component. The fourth regenerates the new independent prediction vectors and verifies the report. Omit --check only for a deliberate rebuild. The experiment inherits the frozen V6 components. See the [V6 reproduction steps](../V6/README.md).

## Sources and labels

Keep the [V5 data restrictions](../V5/README.md#data-sources), [V3 notices](../V3/notices.json) and original attributions. All new messages and offset annotations are synthetic or AI-authored. Different writers worked separately within the same model family. Preserve the evaluation sets for replay only.

| Partition | Retained | Overlaps excluded | Use |
| --- | ---: | ---: | --- |
| payments | 457 | 3 | Conversational reports and distracting numbers |
| shares | 416 | 4 | Group payments and incomplete amounts |
| context | 386 | 4 | Missing details, estimates, rates and other intents |
| roles | 360 | 0 | Additional amount role and reason training after development analysis |
| dev | 297 | 23 | Operating points and error analysis |
| blind | 387 | 13 | Fresh V7 evaluation |

The original 16,620 V6 training examples plus the first three partitions train the new intent, event and readiness heads. The four new training partitions supervise reasons on their 1,395 personal expenses. Span training starts with those same 1,395, 690 item or merchant slots recovered from old training templates, and 2,796 annotated training messages. The latter include 1,100 earlier examples, 676 V6 cases and 1,020 V6B contrasts. The span input table has 5,105 rows including non-events, which the conditional span fit excludes. A field with no possible candidate or without a unique matching gold candidate cannot supervise that field. All such evaluation cases still count.

The offset files use an ID, SHA-256 of the unchanged source, and zero-based half-open Unicode code point intervals. Empty intervals mean absent fields. Numeric intervals must cover a complete number. The 510 development and 1,808 historical evaluation annotations are separate from training. Older purchase labels describe one primary item or service, using a merchant if the item is missing. Multiple prices use the first related purchase for this annotation only. The original Swift ledger fixtures retain all their lines. Exact matches compare case-sensitive source strings, so repeated identical strings at different positions are indistinguishable in these scores.

In new data the item is a concise product or service phrase. The paid field is the explicit personal numeric total. A separate bill field holds the stated shared total. Estimates, rates and unstated shares do not supply a personal payment. Some messages include a clear total alongside quantities or dates. Their spans remain supervised and the single-number policy holds them for review. Separately authored cases can disagree about modifiers, merchants, and whether an incomplete payment should be labeled purchase or clarify.

## Read the results

- **intent.csv** compares the 12 rows for each original intent task. V6B shares V6's intent decisions. The binary routing metrics retain earlier definitions. The accuracy column covers top-label classification when original ten-way labels exist. A blank denotes an unavailable metric. Several views overlap.
- **recognition.csv** compares V6, V6B and V7 on recognition of a personal expense and eligibility for verification. It also retains two ratings for each of four earlier datasets. Do not treat the two reviewers as separate messages.
- **extraction.csv** scores V7 on all labeled rows in the five fully annotated sets. The annotatedOnly rows cover earlier positive examples. The controlled rows apply one shared V7 extractor and eligibility score behind each version's purchase route. The final eligibility score includes V6 evidence, so this comparison measures the effect of replacing only the route. It cannot reconstruct a native extractor for V1 through V6B.
- **cases.csv** references each source by ID. It includes all development and test messages once each, original intent decisions, available reference fields, V7's predictions, and half-open character offsets. N/A means no annotation. A blank field in an annotated example means the field should be absent. Fields that could start spreadsheet formulas receive a leading apostrophe. Import item and price columns as text to preserve punctuation and trailing zeros.
- **v7_evaluation.json** adds confusion matrices, illustrative Wilson intervals for recall and precision, paired routing comparisons, the Swift corpus and the earlier public price annotations. The public annotations do not establish who paid. A numeric substring inside one stated price tests digit copying only, with no guarantee about the scale, units or currency. Literal scores retain currency affixes, written amounts and all multi-price cases.

The exact field metrics count wrong nonempty copies as one false positive and one miss. Accuracy includes correct empty answers. Complete means the expense decision and all three fields agree. Transaction also requires the right reason on a personal expense. Proposal requires an eligible transaction with all fields correct. A correct hold contributes to accuracy without increasing precision or recall. The classifier scores are uncalibrated. A score above the selected threshold never authorizes a ledger write.

## Model boundaries

The new learners use sparse context features, normalized word shapes, local prefixes and suffixes, and the position of observed numbers. They learn to rank contiguous candidate intervals against an empty option. Item spans begin and end with a word, span at most eight tokens, and cannot include a numeric or currency token. A numeric field can only select a digit sequence from the current message with optional internal comma or period groups. One interval cannot fill both monetary roles. These are exact text proposals. The downstream app would still need currency and locale verification, parsing, review of uncertainty and duplicate protection.

The development procedure minimizes the largest shortfall below 98% across the applicable mean precision, recall and accuracy, then total shortfall, recall and precision in that order. It gives each development view equal weight. Field cutoffs use labeled positive messages before gating or resolving a collision. The eligibility sweep includes errors from earlier stages. In the selected configuration, purchase intent uses the frozen V6 score with a lower threshold. Event recognition averages 75% V6 and 25% newly trained event score. Eligibility requires the event, one acceptable number, both item and payment, and no bill. Then it averages V6's readiness score and the conditional probability of a clear report. No one field by itself guarantees a correct proposal.
