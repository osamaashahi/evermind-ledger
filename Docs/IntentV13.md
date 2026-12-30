# V13 joint transaction and hold model

[Reproduce and try the tools](../Intelligence/V13/README.md) · [All scores](../Intelligence/Results/v13_evaluation.json) · [Error analysis](../Intelligence/Results/v13_diagnostics.json) · [Pilot and privacy plan](ConfirmedPilot.md)

**Build the confirmation-first iPhone experience now. Pause a general V14 training run.** The primary hybrid found six additional correct purchases at the cost of eight additional incorrect proposals. V12 and V13 both got exactly 3,059 of 3,256 decisions right. The research models remain offline. No app data collection or automatic recording was enabled.

## Main result

Twelve fully labeled test groups contain 3,256 messages, including 809 eligible purchases. A proposal must have the expected disposition, exact item, personal payment and shared total. A wrong active record counts once against precision and once against recall, with one accuracy error. Correctly withholding an expense counts toward accuracy. The historical test sets informed successive research iterations. Only public13 is fresh.

| Model | Correct | False | Missed | Precision | Recall | F1 | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V7 | 610 | 192 | 199 | 76.1% | 75.4% | 75.7% | 90.8% |
| V8 | 658 | 184 | 151 | 78.1% | 81.3% | 79.7% | 92.0% |
| V9 neural control | 629 | 148 | 180 | 81.0% | 77.8% | 79.3% | 92.2% |
| V9 neural | 649 | 139 | 160 | 82.4% | 80.2% | 81.3% | 93.1% |
| V9 hybrid | 667 | 146 | 142 | 82.0% | 82.4% | 82.2% | 93.3% |
| V10 neural control | 653 | 178 | 156 | 78.6% | 80.7% | 79.6% | 92.4% |
| V10 neural | 644 | 175 | 165 | 78.6% | 79.6% | 79.1% | 92.2% |
| V10 hybrid | 658 | 142 | 151 | 82.2% | 81.3% | 81.8% | 93.2% |
| V11 joint control | 663 | 162 | 146 | 80.4% | 82.0% | 81.2% | 92.8% |
| V11 joint | 658 | 146 | 151 | 81.8% | 81.3% | 81.6% | 93.1% |
| V11 joint + checker | 665 | 157 | 144 | 80.9% | 82.2% | 81.5% | 92.9% |
| V11 hybrid | 662 | 139 | 147 | 82.6% | 81.8% | 82.2% | 93.3% |
| V12 expanded | 670 | 140 | 139 | 82.7% | 82.8% | 82.8% | 93.6% |
| V12 verifier control | 664 | 135 | 145 | 83.1% | 82.1% | 82.6% | 93.6% |
| V12 verified | 664 | 135 | 145 | 83.1% | 82.1% | 82.6% | 93.6% |
| V12 hybrid | 671 | 121 | 138 | 84.7% | 82.9% | 83.8% | 93.9% |
| V13 control | 676 | 128 | 133 | 84.1% | 83.6% | 83.8% | 93.9% |
| V13 joint | 674 | 123 | 135 | 84.6% | 83.3% | 83.9% | 94.1% |
| V13 gated | 667 | 117 | 142 | 85.1% | 82.4% | 83.7% | 94.0% |
| V13 hybrid | 677 | 129 | 132 | 84.0% | 83.7% | 83.8% | 93.9% |

* **V12 versus V13.** Hybrid precision declined by 0.73 percentage points and recall increased by 0.74. F1 moved from 83.823% to 83.839%. V13 recovered 11 correct purchases and lost five. On ineligible messages it corrected six unwanted proposals and introduced 12. Both got the same total number of decisions right.
* **Other V13 variants.** The separately selected joint variant had the best native F1 at 83.94% and accuracy at 94.10%. The gated variant had the highest precision at 85.08%. Picking a different primary after inspecting test scores would bias the comparison. Keep V12 as a reference for the first confirmation-first pilot and measure these alternatives in shadow mode.
* **Original V12 benchmark.** On the same 3,217 messages as the previous report, V13 found 676 exact purchases with 126 errors. V12 found 670 with 119 errors. Both round to 84.2% F1. Appending the new 39 messages explains the difference from those earlier results.

### Why bypassing the detector was risky

Removing the old expense veto exposed **22 additional proposals**. Ten were correct, an incremental precision of 45.5%. Of the 12 incorrect activations, three were corrections and three were price quotes. The rest included a denial, a plan, a question, a refund, an ambiguous request and a purchase missing the item. The classifier saw evidence of money but lacked enough evidence to create a personal expense.

| Model | Correct | False | Missed | Precision | Recall | F1 | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Restore event veto | 667 | 117 | 142 | 85.1% | 82.4% | 83.7% | 94.0% |
| Omit new V13 data | 676 | 128 | 133 | 84.1% | 83.6% | 83.8% | 93.9% |
| Remove joint score | 679 | 129 | 130 | 84.0% | 83.9% | 84.0% | 93.9% |
| Remove V12 candidate score | 678 | 131 | 131 | 83.8% | 83.8% | 83.8% | 94.0% |
| Frozen hybrid | 677 | 129 | 132 | 84.0% | 83.7% | 83.8% | 93.9% |

All rows above keep the 0.22 cutoff. The no-joint row uses V12 scores without its old event veto. It also differs from the original V12 cutoff of 0.19. At these settings the new joint score cost two correct purchases and removed zero incorrect proposals. Refitting with the 113 usable new training messages added one correct and one incorrect proposal. The standalone joint variant was tuned separately and uses a different decision rule.

## Where the remaining errors occur

Of 806 V13 hybrid proposals, 677 were correct, 64 correctly identified the money but returned a different item string, and 65 should have been held. Another 68 eligible purchases received no proposal. The following table counts each eligible purchase at its first failure. Losing a ranking contest counts before applying the final threshold.

| Model | Unsafe number | Absent from shortlist | Event veto | Outranked | Below cutoff | Correct |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| V13 control | 6 | 4 | 0 | 85 | 38 | 676 |
| V13 joint | 6 | 4 | 0 | 81 | 44 | 674 |
| V13 gated | 6 | 4 | 32 | 78 | 22 | 667 |
| V13 hybrid | 6 | 4 | 0 | 84 | 38 | 677 |

The hybrid never vetoes an item solely at expense detection. In the final outputs, 24 eligible messages received neither a proposal nor an expense flag. This describes the resulting decision. It is distinct from the gated model's 32 early vetoes. On 38 additional messages the correct candidate ranked first but fell below the final threshold.

* The correct item and payment appeared in the candidate list for 799/809 (98.8%). Six failed the number check and four had no matching pair. Perfect selection could not yield 99% recall on this benchmark.
* With the current ranking, relaxing only the final threshold could reach at most 715/809 (88.4%) recall, even ignoring any additional false proposals.
* For 98% recall, the model would need 793 exact proposals, 116 more than today. At that count, 98% precision allows at most 16 incorrect proposals. The equivalent 99% point requires 801 correct and allows at most eight incorrect.

### Exact proposal F1 by dataset

V9 onward use the hybrid variants. The final three rows are overlapping aggregates. The public total includes the archive.

| Test | Messages | Eligible | V7 | V8 | V9 | V10 | V11 hybrid | V12 hybrid | V13 hybrid |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| archive | 127 | 36 | 52.5% | 58.5% | 71.4% | 71.4% | 70.6% | 76.5% | 76.5% |
| blind10 | 411 | 130 | 80.6% | 91.0% | 84.6% | 84.2% | 83.1% | 83.4% | 83.8% |
| blind6 | 437 | 104 | 77.6% | 77.5% | 79.4% | 76.5% | 81.0% | 82.9% | 84.8% |
| blind6b | 381 | 112 | 80.2% | 82.9% | 84.8% | 80.7% | 82.4% | 85.2% | 82.3% |
| blind7 | 387 | 109 | 82.0% | 85.0% | 89.8% | 89.3% | 86.1% | 88.0% | 89.4% |
| blind8 | 420 | 116 | 89.9% | 92.5% | 93.3% | 93.2% | 92.4% | 93.2% | 93.3% |
| blind9 | 427 | 128 | 82.9% | 86.9% | 89.6% | 89.6% | 92.2% | 93.4% | 93.0% |
| public10 | 207 | 12 | 0.0% | 21.4% | 30.8% | 25.0% | 18.2% | 27.3% | 21.1% |
| public11 | 146 | 12 | 13.8% | 12.1% | 26.7% | 44.4% | 32.0% | 27.3% | 32.0% |
| public12 | 35 | 14 | 30.8% | 53.3% | 55.2% | 60.0% | 66.7% | 62.1% | 62.1% |
| public13 | 39 | 6 | 16.7% | 57.1% | 36.4% | 40.0% | 18.2% | 22.2% | 20.0% |
| public9 | 239 | 30 | 36.1% | 37.1% | 53.3% | 56.1% | 60.7% | 58.2% | 58.2% |
| allLayered12 | 3217 | 803 | 76.2% | 79.9% | 82.6% | 82.1% | 82.7% | 84.2% | 84.2% |
| allLayered13 | 3256 | 809 | 75.7% | 79.7% | 82.2% | 81.8% | 82.2% | 83.8% | 83.8% |
| allPublic13 | 793 | 110 | 32.1% | 40.8% | 52.2% | 56.0% | 54.7% | 56.6% | 56.3% |

## Public messages

Across the 793 public cases with transaction annotations, the hybrid recovered 58 of 110 purchases. It emitted 38 incorrect proposals. Precision was 60.4%, recall 52.7% and F1 56.3%, slightly below V12's 56.6% F1. The separately selected joint model recovered 66 with 43 incorrect, reaching 60.3% F1. A stronger result on older public tests does not establish readiness for an everyday user.

### Fresh examples only

| Model | Correct | False | Missed | Precision | Recall | F1 | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V9 hybrid | 2 | 3 | 4 | 40.0% | 33.3% | 36.4% | 87.2% |
| V10 hybrid | 2 | 2 | 4 | 50.0% | 33.3% | 40.0% | 87.2% |
| V11 hybrid | 1 | 4 | 5 | 20.0% | 16.7% | 18.2% | 82.1% |
| V12 hybrid | 1 | 2 | 5 | 33.3% | 16.7% | 22.2% | 87.2% |
| V13 control | 1 | 3 | 5 | 25.0% | 16.7% | 20.0% | 84.6% |
| V13 joint | 2 | 3 | 4 | 40.0% | 33.3% | 36.4% | 87.2% |
| V13 gated | 1 | 2 | 5 | 33.3% | 16.7% | 22.2% | 87.2% |
| V13 hybrid | 1 | 3 | 5 | 25.0% | 16.7% | 20.0% | 84.6% |

Only six of the 39 new messages qualified for a proposal. On those six, the primary hybrid got one exactly right. One was excluded by the number check, three lost at ranking and one failed the final cutoff. Compared with V12 the only changed active proposal converted a quoted price into a purchase in [V13F0242](../Intelligence/V13/public.csv). See the [forum credits](../Intelligence/V13/forum_credits.csv).

A second AI reader saw only the text and ID. The two readings agreed on all 39 dispositions and the six eligible item and amount pairs. Agreement is encouraging but cannot substitute for human adjudication. We resampled 36 contributor groups in pairs 4,000 times. Of these, 3,845 draws supported all metrics for both hybrids. The central 95% range for the V13 minus V12 F1 difference was −12.7 to 0.0 percentage points. This small, selected test is sensitive to single messages and topic bias.

## What the model learned

[The protocol](../Intelligence/V13/Protocol.md) defined the V13 hybrid as the primary comparison. The scoring code, fitted weights, [operating points](../Intelligence/V13/recipe.json) and [development sweep](../Intelligence/Results/v13_validation.json) were frozen at 67d5b3d before running V13 on the test sets.

**One decision per message.** The [joint model](../Intelligence/v13_joint.py) assigns hold a reference score of zero. Every grounded item and price pair gets a score combining shared evidence and its own evidence. A single softmax normalizes all the pairs together with hold. Training increases the probability of the complete reference purchase or the hold alternative using one cross-entropy loss per message. The strongest non-hold option must pass a development-selected threshold to be proposed. It need not beat hold individually. These are scores for making a decision, not calibrated confidence levels.

The model uses the frozen V11 neural encoder and up to 32 V12 item and payment candidates. It learns from neural intent, expense, review, numerical role and pointer signals, together with nearby words, item boundaries and phrases around the masked item. A feature must occur in three separate training messages. No item catalog, market rule or currency list is used. A price must come from the current message. V12's spaced dash ambiguity remains, so signs need explicit validation in the ledger.

**Training.** The [trainer](../Intelligence/v13_fit.py) consumes the V12 five-fold predictions. Families, linked templates, available contributor keys and normalized text variants stayed together. Each example was scored by two neural models trained on the other four folds. The 25,102 messages yielded 12,656 supervised decisions. Another 4,950 lacked eligibility labels, 6,442 had no candidate and 1,054 positive messages had no unique matching candidate. Missing positives were skipped. The pretrained networks also scored the later public training passages, which were absent from their training.

| Source | Hold | Purchase | Decisions | Candidate pairs |
| --- | ---: | ---: | ---: | ---: |
| Historical out-of-fold predictions | 9,406 | 3,250 | 12,656 | 276,428 |
| V12 public training | 28 | 27 | 55 | 1,508 |
| V13 public training | 85 | 28 | 113 | 3,261 |
| Total | 9,519 | 3,305 | 12,824 | 281,197 |

The fitted model has 18,710 shared features and 109,773 candidate features. Stochastic gradient descent ran for 16 epochs with an inverse square root learning rate, averaging the final six epochs. Generated families were downweighted and V12/V13 public examples received double weight. V12's checker and historical model votes enter only the final hybrid score. They would have seen training inputs and never enter the new learned features.

**Selection.** Four development groups received equal weight, pooling the public development data. We minimized the largest shortfall from 98% in precision, recall and accuracy, then total shortfall and recall. The best hybrid used the smallest tested nonzero joint weight. That is weak evidence for relying heavily on the new model.

* **V13 hybrid** uses 85% V12 candidate score before its event gate and 15% new joint probability. The cutoff is 0.22. Development chose zero additional scaling by the old expense score. The neural expense signal remains inside the learned model.
* **V13 gated** restores the original 0.62 event requirement, keeping the rest identical.
* **V13 control** retrains without the V13 training set at the hybrid settings. Vocabulary and shuffle order can also change. This measures the effect of the whole refit.
* **V13 joint** uses the new probability multiplied by the prior expense score, selected separately at a 0.19 cutoff. The V12 candidate score has zero weight. Candidate generation and the underlying neural features remain shared.

All four retain V12's intent decisions. A newly accepted proposal implies a detected event. The original detector score remains available for audit. If the old detector would have declined the purchase, the reported event score is raised to the old cutoff for consistency. The final expense counter can therefore differ from the standalone intent counter.

## New public language

The [forum source](../Intelligence/V13/Forum.md) contributed 192 English passages from cooking questions, answers and comments. The [chat and writing sources](../Intelligence/V13/Dialog.md) supplied 50 typed IRC messages and 38 personal blog passages. All use public sources with reuse terms, credits and modification notes. The dates and contexts suggest human writers. We cannot verify authorship or real transactions. No user ledger data was used.

| Partition | Profiles or owners | Messages | Reported expenses | Personal amounts | Eligible |
| --- | ---: | ---: | ---: | ---: | ---: |
| Train | 141 | 192 | 112 | 58 | 30 |
| Development | 37 | 49 | 18 | 10 | 6 |
| Public test | 36 | 39 | 20 | 11 | 6 |
| Total | 214 | 280 | 150 | 79 | 42 |

This is primarily a collection of difficult holds. Only two of 50 chat messages were eligible, both outside the fresh test. One travel writer supplied ten of the 30 eligible training purchases. The test contains 33 forum excerpts, three chat messages and three blog passages. We grouped by contributor, filtered historical text and price variants and reconstructed all excerpts from source snapshots. Multiple accounts, later revisions and shared threads remain possible. All new labels were assigned by AI. The independent review tool is available for human adjudication. No human-reviewed test was obtained.

## Expense detection and extraction

The hybrid detected 1,659 of 1,732 reported expenses with 91 false detections (94.8% precision, 95.8% recall). Proposal eligibility without checking fields was 91.9% precise with 91.6% recall. That easier score hides 64 incorrect item strings.

| Model | Item F1 | Paid F1 | Bill F1 | Full record F1 | Role accuracy |
| --- | ---: | ---: | ---: | ---: | ---: |
| V9 hybrid | 80.7% | 90.7% | 72.6% | 75.1% | 91.8% |
| V10 hybrid | 81.5% | 92.0% | 70.0% | 76.4% | 93.0% |
| V11 hybrid | 82.1% | 92.4% | 76.9% | 77.5% | 93.5% |
| V12 hybrid | 82.4% | 92.5% | 76.9% | 78.1% | 93.6% |
| V13 control | 82.2% | 92.6% | 76.9% | 78.0% | 93.6% |
| V13 joint | 82.4% | 92.4% | 76.9% | 77.9% | 93.5% |
| V13 gated | 82.2% | 92.5% | 76.9% | 77.9% | 93.6% |
| V13 hybrid | 82.2% | 92.6% | 76.9% | 77.9% | 93.6% |

Full record F1 includes expenses that require review. The role accuracy column measures personal payment, shared bill or other at annotated numbers. The unchanged raw V11 model scored 78.4% on 421 blind10 eight-way role labels and 63.6% on 264 public10 numbers. The new data carries no new eight-way role supervision.

* **Proposal risks.** V13 emitted 46 personal prices without an annotated personal amount, up from 37 in V12. Three false activations involved another payer, down from four. Two proposals used a group bill as the personal payment. The risk categories may overlap.
* **Review fields.** Including held expenses shown for editing, 107 suggested personal prices lacked a reference personal payment. Eight of 82 group bills became the personal payment in the suggested fields. Nine of 49 unknown shares were given an amount.
* **Earlier fixtures.** Of 51 priced single purchases in the 144-message Swift fixture replay, 50 had exact joint fields. Nine of 75 holds and three of 16 multi-line cases were marked ready. The historical price benchmark matched 197/208 single numeric prices and marked zero of 348 missing-price cases ready. These were offline fixtures. They do not establish iPhone behavior.

## Purchase routing on all datasets

All 31 variants were scored at their own thresholds on 7,097 test messages across 25 datasets. Eleven development datasets add 2,608 unique messages and are excluded below. This binary task asks whether the intent is a purchase. Pre-V7 versions only classify intent. The controlled comparison in the full report also evaluates each classifier's gate with a common V13 extraction path. V6B shares V6 routing. V13 keeps V12 intent outputs unchanged.

| Model | Correct | False | Missed | Precision | Recall | F1 | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V1 | 1602 | 200 | 1494 | 88.9% | 51.7% | 65.4% | 76.1% |
| V2 | 2225 | 268 | 871 | 89.2% | 71.9% | 79.6% | 84.0% |
| V3 public | 2241 | 279 | 855 | 88.9% | 72.4% | 79.8% | 84.0% |
| V3 combined | 2395 | 279 | 701 | 89.6% | 77.4% | 83.0% | 86.2% |
| V4 | 2452 | 260 | 644 | 90.4% | 79.2% | 84.4% | 87.3% |
| V4B | 2508 | 238 | 588 | 91.3% | 81.0% | 85.9% | 88.4% |
| Independent | 2525 | 307 | 571 | 89.2% | 81.6% | 85.2% | 87.6% |
| Independent retrained | 2392 | 177 | 704 | 93.1% | 77.3% | 84.4% | 87.6% |
| V5 | 2488 | 181 | 608 | 93.2% | 80.4% | 86.3% | 88.9% |
| V6 | 2653 | 211 | 443 | 92.6% | 85.7% | 89.0% | 90.8% |
| V6B | 2653 | 211 | 443 | 92.6% | 85.7% | 89.0% | 90.8% |
| V7 | 2691 | 234 | 405 | 92.0% | 86.9% | 89.4% | 91.0% |
| V8 | 2741 | 254 | 355 | 91.5% | 88.5% | 90.0% | 91.4% |
| V9 neural control | 2613 | 166 | 483 | 94.0% | 84.4% | 89.0% | 90.9% |
| V9 neural | 2702 | 141 | 394 | 95.0% | 87.3% | 91.0% | 92.5% |
| V9 hybrid | 2840 | 217 | 256 | 92.9% | 91.7% | 92.3% | 93.3% |
| V10 neural control | 2893 | 311 | 203 | 90.3% | 93.4% | 91.8% | 92.8% |
| V10 neural | 2880 | 285 | 216 | 91.0% | 93.0% | 92.0% | 92.9% |
| V10 hybrid | 2886 | 211 | 210 | 93.2% | 93.2% | 93.2% | 94.1% |
| V11 joint control | 2872 | 281 | 224 | 91.1% | 92.8% | 91.9% | 92.9% |
| V11 joint | 2851 | 246 | 245 | 92.1% | 92.1% | 92.1% | 93.1% |
| V11 joint + checker | 2851 | 246 | 245 | 92.1% | 92.1% | 92.1% | 93.1% |
| V11 hybrid | 2877 | 205 | 219 | 93.3% | 92.9% | 93.1% | 94.0% |
| V12 expanded | 2877 | 205 | 219 | 93.3% | 92.9% | 93.1% | 94.0% |
| V12 verifier control | 2877 | 205 | 219 | 93.3% | 92.9% | 93.1% | 94.0% |
| V12 verified | 2877 | 205 | 219 | 93.3% | 92.9% | 93.1% | 94.0% |
| V12 hybrid | 2877 | 205 | 219 | 93.3% | 92.9% | 93.1% | 94.0% |
| V13 control | 2877 | 205 | 219 | 93.3% | 92.9% | 93.1% | 94.0% |
| V13 joint | 2877 | 205 | 219 | 93.3% | 92.9% | 93.1% | 94.0% |
| V13 gated | 2877 | 205 | 219 | 93.3% | 92.9% | 93.1% | 94.0% |
| V13 hybrid | 2877 | 205 | 219 | 93.3% | 92.9% | 93.1% | 94.0% |

The full comparison includes individual tests, development, supported ten-class results, subsets, historical price checks, eligibility, field-only tests, role metrics and fixed-threshold experiments. Historical ten-class macro F1 gives zero for an absent class. The binary scores here are unaffected. Accuracy values are rounded directly from the unrounded fractions.

## Reproduction and release decision

The [reproduction guide](../Intelligence/V13/README.md) covers refitting, fresh evaluation, frozen replay and offline review. All 117 research tests passed. We repeated both fits using separately rebuilt V12 folds. The four historical baseline comparisons in Chromium matched the Python replay along with V13 on all 9,705 messages, including top label, intent decision, expense, eligibility, reason and field offsets. Browser numerical roles matched on 810 annotated positions for each model from V10 to V13. The dashboard checks covered 797 views and 54,034 metric cells. We tested the offline blind review workflow and verified that feeding it the reference labels reproduces each native proposal score. This was a software check. It supplies no new human judgments.

**No model here meets the release target for automatic entry.** Use an editable draft with one explicit save and a manual fallback. The next product milestone should measure time to a correct entry, changes by field, undo, abandonment and misses on an actual iPhone. The [pilot criteria](ConfirmedPilot.md) distinguish local learning, optional aggregate counts and separately consented examples. The current synthetic-data QA build still needs the privacy, export, recovery, erasure and device checks described there. This experiment made no changes to the iOS target and measured no device inference time.
