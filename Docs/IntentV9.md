# Evermind V9 neural transaction extraction

[Reproduce the models and build the offline tools](../Intelligence/V9/README.md) · [All results](../Intelligence/Results/v9_evaluation.json) · [Failure analysis](../Intelligence/Results/v9_diagnostics.json) · [Development sweeps](../Intelligence/Results/v9_validation.json)

**Keep confirmation mandatory.** On the new author-held-out public sample, the hybrid returned 16 correct proposals out of 30 and overlooked or misidentified 14 of 30 eligible payments. A 91.6% accuracy figure includes 203 correct holds. It would be misleading to call this safe for automatic entry. No iOS or ledger behavior changed. The 98–99% goal remains open.

The [protocol](https://github.com/osamaashahi/evermind-ledger/commit/976729f), [public partitions](https://github.com/osamaashahi/evermind-ledger/commit/fec6e78) and [model and evaluation freeze](https://github.com/osamaashahi/evermind-ledger/commit/8339465) preceded test scoring. There are 6,259 test messages across 20 groups and 2,311 development messages across seven groups. No development messages enter the test totals. Subgroups and aggregates overlap the originals.

## Exact proposals

For a correct proposal the message must qualify and all three fields must match the reference, including absent values. An omitted eligible payment is a miss. A wrong payload on an eligible message costs both a miss and a false proposal, and one accuracy error. Holding an ineligible payment helps accuracy only. This is a strict literal comparison. The seven fully labeled test groups comprise 2,418 messages with 635 eligible payments. The sample is mostly synthetic.

| Model | Exact | False | Missed | Precision | Recall | F1 | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V7 | 499 | 129 | 136 | 79.5% | 78.6% | 79.0% | 91.8% |
| V8 | 520 | 125 | 115 | 80.6% | 81.9% | 81.2% | 92.6% |
| Neural control | 508 | 92 | 127 | 84.7% | 80.0% | 82.3% | 93.1% |
| V9 neural | 527 | 84 | 108 | 86.3% | 83.0% | 84.6% | 94.2% |
| V9 hybrid | 539 | 92 | 96 | 85.4% | 84.9% | 85.2% | 94.3% |

V9 hybrid gained 45 correct eligible transactions and lost 26 relative to V8. On ineligible messages it eliminated 39 false proposals and introduced 18. Of its 92 incorrect proposals, 50 had incorrect fields on eligible payments and 42 should have been held. Across all 635 eligible payments, V9 would need at least 623 exact proposals to achieve 98% recall. At that count it could afford at most 12 incorrect proposals for 98% precision.

**The standalone neural model is a viable smaller research candidate.** It emitted eight fewer incorrect proposals than the hybrid while missing 12 additional exact payments. Its item and amount scores require no previous model at inference. The joint experiment computes previous scores for all arms. The neural-only recipes give them zero weight. Neither version qualifies for automatic recording.

### Precision / recall / F1 by test group

| Test group | Messages | Eligible | V8 | V9 neural | V9 hybrid |
| --- | ---: | ---: | --- | --- | --- |
| blind6 | 437 | 104 | 77.1% / 77.9% / 77.5% | 83.7% / 78.8% / 81.2% | 81.0% / 77.9% / 79.4% |
| blind6b | 381 | 112 | 83.6% / 82.1% / 82.9% | 88.1% / 79.5% / 83.6% | 87.6% / 82.1% / 84.8% |
| blind7 | 387 | 109 | 86.7% / 83.5% / 85.0% | 90.2% / 84.4% / 87.2% | 90.7% / 89.0% / 89.8% |
| blind8 | 420 | 116 | 89.5% / 95.7% / 92.5% | 91.5% / 93.1% / 92.3% | 90.3% / 96.6% / 93.3% |
| archive | 127 | 36 | 65.5% / 52.8% / 58.5% | 70.6% / 66.7% / 68.6% | 73.5% / 69.4% / 71.4% |
| blind9 | 427 | 128 | 85.6% / 88.3% / 86.9% | 90.6% / 90.6% / 90.6% | 88.5% / 90.6% / 89.6% |
| public9 | 239 | 30 | 32.5% / 43.3% / 37.1% | 53.3% / 53.3% / 53.3% | 53.3% / 53.3% / 53.3% |

The hybrid matched or improved the exact proposal counts and reduced false proposals on all seven groups versus V8. It did lose individual cases. The neural-only model outperformed the hybrid on blind9 precision, with the same recall. On public9 both made 16 correct and 14 incorrect proposals. The neural model sent ten wrong item payloads and four ineligible proposals. The hybrid sent eight wrong item payloads and six ineligible proposals. Their accuracies differ because a wrong payload counts as one accuracy error.

## What new public training data changed

We selected 1,189 likely human-written public passages from 1,083 author groups across Travel, Bicycles, Lifehacks and Beer, Wine & Spirits. The author-disjoint split has 757 training messages from 687 groups, 193 development messages from 169 groups and 239 held-out messages from 227 groups. All are attributed and linked in the [credit file](../Intelligence/V9/credits.csv). Original postings predate August 2021. Their authorship and payments are unverified. Public passages and the separate AI-written examples have provisional AI labels. Neither set measures expected production accuracy.

Of 757 additional public training rows, 441 report expenses, 168 have a labeled personal payment and only 82 qualify for a proposal. The public development and test sets have 24 and 30 eligible rows respectively. The separate blind test retained 427 of 450 AI-written messages after duplicate checks. The training-only 880 synthetic variants appear in both control and treatment.

* With identical settings on public9, adding the 757 public rows changed neural-only exact proposals from 11 to 16, false proposals from 17 to 14, and F1 from 37.9% to 53.3%. On pooled tests F1 rose from 82.3% to 84.6%. On blind9 both scored 90.6% F1 rounded.
* With the final hybrid settings fixed, removing public training from both the networks and verifier lowered public9 F1 from 53.3% to 41.4%. Removing V8 field votes alone raised public9 F1 to 55.2% but lowered pooled F1 to 84.8%. These diagnostic ablations were never used to select a winner.
* On public9 the hybrid improved precision by 20.8 percentage points versus V8 and recall by 10.0 points. A paired bootstrap of 4,000 resamples of author groups gave approximate 95% intervals of +4.8 to +37.7 points for precision and −7.7 to +27.3 points for recall. A recall improvement remains uncertain. The Wilson interval for each absolute rate is 36.1–69.8%. Selection bias, annotation error, shared threads and training randomness are outside those intervals.
* The travel subset had 2 of 7 eligible transactions correct with 4 false proposals. The other communities had 14 of 23 correct with 10 false proposals. These are very small subsets. The prior public archive improved from 19 to 25 correct of 36, with one fewer false proposal.

## Why the system still fails

The hybrid recognized reported expenses on public9 at 91.7% precision and 93.7% recall. Eligibility precision and recall were both 80.0%. Exact proposals fell to 53.3% on both measures.

1. **Item boundaries and meaning.** All 24 proposals on eligible public payments had the correct amount. Eight had the wrong item. Some were modifier mismatches, while others selected a merchant or nearby unrelated words. Of six eligible holds, one missed the event, one lacked fields and four fell below threshold. The decoder cannot express items containing numeric tokens. Its training loss skipped 44 of 389 public item labels, including five eligible examples, because they had ambiguous or unavailable boundaries.
2. **Numerical roles.** Six ineligible public messages received proposals. Four lacked a price, one lacked the item and one was an estimate. Years, product identifiers and quantities can look like payments. The model filled a personal amount on 26 messages without that label, including all four unknown-share group bills. All four bills were withheld at the final gate. Across the seven tests one group total still reached a proposal as a personal amount.
3. **The simplified contract has limits.** The guard withholds leading decimals, attached currency codes, abbreviations, signs, fractions, non-ASCII digits and unsupported grouping. It held three eligible blind9 cases. Shared costs, multiple lines and written numbers need different representations. On the original 144 Swift fixtures V9 recovered all 51 single priced item/amount pairs. It missed all 16 multi-line purchases as complete transactions and marked four ready. It marked nine of 75 expected holds ready. On older public sources, it copied 193 of 208 single numeric price references, up from 187. One of 348 missing-price cases was marked ready.

## Purchase routing across all versions

Micro totals below count each original test row once. They answer whether the classifier routed a message as a purchase under its original threshold. The sets mix binary and ten-class labels and differ in treatment of incomplete payments. See the explorer for per-set top-label accuracy, macro F1 and the separate comparison using a common V9 downstream extractor. V6B changes only readiness. Only V7 and later have native extraction.

| Version | Captured | False | Missed | Precision | Recall | F1 | Routing accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V1 | 1443 | 185 | 1204 | 88.6% | 54.5% | 67.5% | 77.8% |
| V2 | 1983 | 239 | 664 | 89.2% | 74.9% | 81.5% | 85.6% |
| V3 public | 1991 | 251 | 656 | 88.8% | 75.2% | 81.4% | 85.5% |
| V3 combined | 2123 | 255 | 524 | 89.3% | 80.2% | 84.5% | 87.6% |
| V4 | 2165 | 235 | 482 | 90.2% | 81.8% | 85.8% | 88.5% |
| V4B | 2207 | 209 | 440 | 91.3% | 83.4% | 87.2% | 89.6% |
| Independent | 2239 | 280 | 408 | 88.9% | 84.6% | 86.7% | 89.0% |
| Independent retrained | 2118 | 163 | 529 | 92.9% | 80.0% | 86.0% | 88.9% |
| V5 | 2200 | 162 | 447 | 93.1% | 83.1% | 87.8% | 90.3% |
| V6 | 2339 | 180 | 308 | 92.9% | 88.4% | 90.6% | 92.2% |
| V6B | 2339 | 180 | 308 | 92.9% | 88.4% | 90.6% | 92.2% |
| V7 | 2367 | 200 | 280 | 92.2% | 89.4% | 90.8% | 92.3% |
| V8 | 2402 | 215 | 245 | 91.8% | 90.7% | 91.3% | 92.7% |
| Neural control | 2308 | 131 | 339 | 94.6% | 87.2% | 90.8% | 92.5% |
| V9 neural | 2361 | 115 | 286 | 95.4% | 89.2% | 92.2% | 93.6% |
| V9 hybrid | 2479 | 177 | 168 | 93.3% | 93.7% | 93.5% | 94.5% |

## Architecture and next experiment

A dependency-free C++17 encoder learns 40-dimensional word, subword and position features. Two contextual convolution layers with dilations one and two and a residual path feed mean and maximum pooling. Sentence heads learn intent, expense recognition, eligibility, reason and empty-field scores. Token heads learn start, end, interior, paid and bill scores. A constrained decoder allows at most one role per numeric token and returns literal spans within the current message. No earlier message is an input. The original repair-quote and coffee-question sequence produces identical coffee logits in either order and alone in V9. This test cannot establish why Apple's earlier model generated 45.

The two seeds use mini-batch AdaGrad, 16% noninitial feature dropout and masked losses for unavailable labels. The neural-only control trains on 21,605 rows and treatment on 22,362. Each new public training row is sampled three times per epoch. Older generated slot variants rotate across epochs. A separate sparse binary logistic verifier learns from single-number examples with known eligibility. It weights negative labels 1.5 times as heavily. Model settings are available in the [recipe](../Intelligence/V9/recipe.json).

## Recommended next experiment

Collect independently reviewed, English, conversational expense entries with explicit references for payer, amount role and acceptable alternative item spans. Include messages with no payable amount. Train a role classifier that separates personal money from totals, rates, dates and product identifiers before selecting the item. Keep the unchanged strict metric and add a second human-adjudicated equivalence metric. Freeze a new author-held-out test before refitting. With zero errors, a two-sided 95% Wilson lower bound of 98% still takes at least 189 qualifying observations for each denominator. Plan for substantially more when errors occur. Continue to require confirmation.

## Verification

All 74 automated tests passed. Repeating training on the reference Linux host with CPython 3.12.14 and g++ 14.2.0 reproduced all four parameter files, both vocabularies and both verifiers byte for byte. The development sweep also reproduced the frozen recipe and history. Offline Chromium matched Python on all 8,570 V8 and V9 top labels, decisions, recognition, eligibility, reasons and span offsets. The results explorer passed 403 task views. Chromium loaded the local HTML in memory because the sandbox blocks direct file navigation. Physical iPhone performance and browser memory on iOS remain unmeasured.

## Protocol before training

Primary endpoint is a fully correct transaction proposal. The targets are at least 98% precision, recall, F1 and accuracy, with 99% as the stretch goal. Include holds on eligible transactions as misses. A wrong proposed field counts as a false output and a missed correct answer. Keep all V8 single-payment rules, including one exact numeric personal payment, a known item, and review on shared, uncertain or mixed transactions. Compare numeric copying, recognition, eligibility, reasons, intent and exact proposals separately. No money moves or ledger writes in this experiment.

### Sources and holdouts

Find additional public English text with credible human provenance, reusable licenses, per-excerpt credit and dates. Treat AI annotations as provisional. Keep public material separate from AI-written messages and from any claim of product performance. Exclude overlaps with prior inputs by ID, canonical text, token sequence and number-masked text. Split new public data deterministically by author before fitting or looking at predictions. Keep each post in one split. Target roughly 65% training, 15% development and 20% held-out. Preserve all older test and development sets, including V8's public travel sample, exclusively for evaluation or their original role. Reserve a separate AI-authored blind test. Do not use test data to construct features, fit parameters, select thresholds or decide which components ship in the research model.

### Architecture and comparison

Train an in-house neural encoder on CPU with learned word and subword features, contextual token layers and multiple supervised tasks. Extract exact item and monetary spans from the current message, allowing empty fields. Assess independently learned verification evidence for personal payment, price role and uncertainty. Compare neural predictions alone and combined with previous evidence. Include a controlled training run excluding the new public training rows. The neural model must have an independent end-to-end score even if the development-selected blend gives an older component more weight.

Use development data only for selecting operating points. Minimize shortfalls below 98% in precision, recall and accuracy. Include payload errors and upstream misses when tuning willingness to propose. Freeze weights, settings and scoring code in Git before evaluating either new test. Report regressions on older messages. Compare all frozen historical versions on all applicable datasets, including previous public and Swift fixtures. Distinguish classifiers without native extraction from a common downstream extractor used to compare routing decisions.

### Development decisions at freeze

Initial models trained with 20,725 previous examples and optionally 757 public training rows. On the 193-row public development set the initial hybrid returned 12 correct proposals out of 22 with 24 eligible. Product numbers, sizes and elapsed time were sometimes copied as money. Before testing, we added 880 training-only synthetic examples to both conditions and introduced stricter notation checks. The final hybrid returned 13 correct out of 20 on the same development set. The two changes together improved public development precision and recall. Some earlier development results fell, notably dev7 proposal recall from 92.5% to 86.25%. This comparison was used to choose the final candidate. It does not isolate the effect of either change.

Both final neural conditions use seeds 907 and 947, 14 epochs and the same neural-only operating point selected with the augmented model. The hybrid gives equal weight to V8 and the neural model for intent and expense recognition. It mixes 40% V8 span votes with 60% neural probabilities. Eligibility takes 75% neural evidence and 25% independent verification, multiplied by the lower of the two selected field confidences. Development determined all operating points. The 0.14 cutoff is a score threshold with no probability interpretation. A positive outcome is a candidate for review only. No test-driven selection or deployment is authorized by this experiment.
