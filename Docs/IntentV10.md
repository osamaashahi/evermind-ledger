# Evermind V10 numerical roles and item extraction

[Reproduction instructions and source credits](../Intelligence/V10/README.md) · [All comparisons](../Intelligence/Results/v10_evaluation.json) · [Development sweeps](../Intelligence/Results/v10_validation.json) · [Error analysis](../Intelligence/Results/v10_diagnostics.json)

**Retain V9 as the exact-proposal baseline and keep confirmation mandatory.** V10 improved purchase routing and extraction of items and personal payments. It also lost 12 correct proposals and returned two more incorrect proposals on the nine comparable tests. Neither model is ready for automatic entry. This research checkpoint changes no iOS or ledger behavior.

We [specified the protocol](https://github.com/osamaashahi/evermind-ledger/commit/78b8e9a), reserved [blind messages](https://github.com/osamaashahi/evermind-ledger/commit/2b7aa03) and [public sources](https://github.com/osamaashahi/evermind-ledger/commit/ab4bf88), and [froze training, decision rules and scoring](https://github.com/osamaashahi/evermind-ledger/commit/3688938) before evaluating new test cases. All 19 variants were compared on their supported tasks. There are 6,877 test messages across 22 groups and 2,424 development messages across eight groups. Additional aggregates and subgroups overlap.

## Exact transaction proposals

All 3,036 messages with complete event and eligibility labels are included once. Of these 777 require a proposal. Missing a qualifying expense costs a miss. Returning the wrong item or amount on an eligible message costs both a miss and a false proposal, and one accuracy error. Correct holds improve accuracy only. The rates below mix synthetic tests with purposively sampled public writing.

| Model | Exact | False | Missed | Precision | Recall | F1 | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V7 | 603 | 164 | 174 | 78.6% | 77.6% | 78.1% | 91.5% |
| V8 | 644 | 153 | 133 | 80.8% | 82.9% | 81.8% | 92.8% |
| V9 neural control | 616 | 126 | 161 | 83.0% | 79.3% | 81.1% | 92.8% |
| V9 neural | 636 | 120 | 141 | 84.1% | 81.9% | 83.0% | 93.5% |
| V9 hybrid | 653 | 122 | 124 | 84.3% | 84.0% | 84.1% | 93.9% |
| V10 neural control | 638 | 155 | 139 | 80.5% | 82.1% | 81.3% | 92.9% |
| V10 neural | 631 | 155 | 146 | 80.3% | 81.2% | 80.7% | 92.6% |
| V10 hybrid | 641 | 124 | 136 | 83.8% | 82.5% | 83.1% | 93.6% |

At least 762 correct proposals are required for 98% recall. At 762 correct, 98% precision allows at most 15 false proposals. V10 returned 641 correct and 124 incorrect. The approximate 95% Wilson intervals are 81.0–86.2% precision and 79.7–85.0% recall, conditional on these labels.

### Why improved fields did not improve exact proposals

| Measure across the nine tests | V9 hybrid | V10 hybrid |
| --- | ---: | ---: |
| Item F1 | 82.8% | 83.7% |
| Personal payment F1 | 91.8% | 92.9% |
| Group total F1 | 74.7% | 70.9% |
| Personal amount extracted where none was labeled | 111 | 84 |
| Group total selected as personal payment | 11 | 13 |
| Group total in a final proposal as personal payment | 2 | 4 |
| Correct eligible transactions | 653 | 641 |
| Wrong fields on eligible transactions | 61 | 66 |
| Ineligible messages proposed | 61 | 58 |

The field metrics include incomplete purchases. A proposal additionally requires a recognized event, a single supported number, complete fields, and an eligibility score above threshold. All 66 eligible V10 proposals with incorrect payloads had a wrong item. Pooled item F1 improved in spite of this regression on the eligible subset.

A paired comparison of the case files shows 10 eligible gains and 22 losses against V9. Nine losses failed event detection, seven were held for missing or shared fields, and six selected the wrong item. On ineligible messages V10 corrected 21 false proposals and introduced 18. Keep the separate risks of incorrect amounts, unsupported spending and inexact item names visible.

### Precision / recall / F1 on each test

| Sample | Rows | Eligible | V9 hybrid | V10 neural | V10 hybrid |
| --- | ---: | ---: | ---: | ---: | ---: |
| blind6 | 437 | 104 | 81.0% / 77.9% / 79.4% | 73.3% / 74.0% / 73.7% | 78.0% / 75.0% / 76.5% |
| blind6b | 381 | 112 | 87.6% / 82.1% / 84.8% | 78.4% / 77.7% / 78.0% | 83.0% / 78.6% / 80.7% |
| blind7 | 387 | 109 | 90.7% / 89.0% / 89.8% | 86.7% / 83.5% / 85.0% | 90.6% / 88.1% / 89.3% |
| blind8 | 420 | 116 | 90.3% / 96.6% / 93.3% | 90.0% / 93.1% / 91.5% | 91.7% / 94.8% / 93.2% |
| blind9 | 427 | 128 | 88.5% / 90.6% / 89.6% | 86.6% / 90.6% / 88.5% | 88.5% / 90.6% / 89.6% |
| blind10 | 411 | 130 | 84.6% / 84.6% / 84.6% | 79.7% / 81.5% / 80.6% | 84.5% / 83.8% / 84.2% |
| archive | 127 | 36 | 73.5% / 69.4% / 71.4% | 68.6% / 66.7% / 67.6% | 73.5% / 69.4% / 71.4% |
| public9 | 239 | 30 | 53.3% / 53.3% / 53.3% | 58.1% / 60.0% / 59.0% | 59.3% / 53.3% / 56.1% |
| public10 | 207 | 12 | 28.6% / 33.3% / 30.8% | 33.3% / 33.3% / 33.3% | 25.0% / 25.0% / 25.0% |
| allPublic10 | 573 | 78 | 57.7% / 57.7% / 57.7% | 59.0% / 59.0% / 59.0% | 60.3% / 56.4% / 58.3% |

The last row pools the three public tests above it. The newest public test includes 207 messages but only 12 eligible purchases. V10 emitted 12 proposals, of which three were correct, two had the wrong item and seven were ineligible. Seven eligible purchases were held, including three missed events. Correctly holding 188 negatives drove accuracy to 92.3%. On the new synthetic test, 109 of 129 proposals were exact and 130 were required. On the 2,418 messages that existed before V10, exact-proposal F1 fell from 85.2% to 84.0%.

## New data and effect of training

A total of 978 likely human-written public excerpts from 913 author groups survived duplicate checks. They predate August 2021 and carry source credits and share-alike licenses. The [source notes](../Intelligence/V10/README.md) describe the six communities, account isolation, selection process and limits. Authors did not submit app entries. Real identities and expenses are unverified. AI assigned the task labels. Many passages describe products, dates or conditions without giving a personal purchase price.

| Public partition | Messages | Author groups | Reported expenses | Personal amounts | Eligible |
| --- | ---: | ---: | ---: | ---: | ---: |
| Training | 658 | 613 | 364 | 55 | 25 |
| Development | 113 | 105 | 65 | 8 | 5 |
| Test | 207 | 195 | 106 | 18 | 12 |

The two neural conditions use the same settings, seeds and operating points. The control trains from scratch on 23,990 messages including 1,628 new training-only synthetic contrasts. The treatment also includes the 658 new public training messages for 24,648 total. The independently AI-written blind test retained 411 messages after removing overlaps.

* Adding public training raised raw eight-way role accuracy from 39.0% to 73.5% on public10 and 77.0% to 80.5% on blind10. Public10 item F1 rose from 59.8% to 71.3%. On the same public test, exact-proposal F1 fell from 37.5% to 33.3% for the neural model. On pooled tests it fell from 81.3% to 80.7%. These are paired training conditions at fixed thresholds selected for the treatment.
* For the hybrid at fixed thresholds, dropping the new public training changed pooled F1 from 83.1% to 82.8%. Removing direct numerical role evidence left F1 at 83.1% rounded and lost one correct proposal. This ablation still benefits from role supervision in the shared encoder. Removing V9 item votes reduced pooled F1 to 81.9%. The original development-selected hybrid remains the research result.
* A 4,000-resample paired bootstrap by public10 author gave an approximate 95% interval of −24.1 to +8.0 percentage points for the change in exact F1 versus V9. There were no eligible gains and one eligible loss. Twelve eligible messages cannot resolve a small model difference.

### Sensitivity to the reference labels

A separate AI reader saw only IDs and text from public10, with no predictions or primary labels. Its nine eligible entries were among the primary reader’s twelve. Eight agreed on both item and amount. One differed by the modifier “new”. Using only this stricter [secondary reading](../Intelligence/Results/v10_second_read.csv), one V10 proposal out of twelve and one V9 proposal out of fourteen matched exactly. The primary score remains unchanged. A second AI pass cannot establish human agreement.

## Numeric roles

The raw classifier scores each number before event detection and monetary selection. Both V10 variants use the same raw output. The older models have no eight-way head. Their shared comparison projects selected source offsets into personal payment, bill and other. Accuracy on that projection improved from 92.5% to 93.4% across the nine tests, while macro F1 decreased from 86.8% to 86.2%. The less frequent bill role needs work.

The table shows gold counts, then precision, recall and F1. Raw macro F1 was 70.2% on blind10 and 65.6% on public10. Macro F1 averages over roles present in each reference set. There were no reference group bills in public10. The denominators reflect numerical tokens, so one message may contribute multiple observations.

| Role | Synthetic support | Synthetic P / R / F1 | Public support | Public P / R / F1 |
| --- | ---: | ---: | ---: | ---: |
| paid | 202 | 83.0% / 94.6% / 88.4% | 18 | 35.5% / 61.1% / 44.9% |
| bill | 28 | 57.6% / 67.9% / 62.3% | 0 | — / — / — |
| quantity | 27 | 69.2% / 33.3% / 45.0% | 42 | 89.2% / 78.6% / 83.5% |
| time | 18 | 72.2% / 72.2% / 72.2% | 67 | 90.8% / 88.1% / 89.4% |
| identifier | 28 | 80.0% / 28.6% / 42.1% | 28 | 73.7% / 50.0% / 59.6% |
| rate | 13 | 78.6% / 84.6% / 81.5% | 30 | 93.8% / 50.0% / 65.2% |
| estimate | 16 | 100.0% / 75.0% / 85.7% | 10 | 44.4% / 40.0% / 42.1% |
| other | 89 | 83.5% / 85.4% / 84.4% | 69 | 66.7% / 84.1% / 74.4% |

## Purchase routing on all 6,877 test messages

These micro totals count each original test row once. Positive means the classifier routed to purchase at its own threshold. The source datasets vary in handling of incomplete purchases. V6B changes only readiness. The explorer separately compares ten-class intent accuracy where supported, and all routing decisions with a common V10 downstream extractor. Only V7 and later emit native fields.

| Model | Captured | False | Missed | Precision | Recall | F1 | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V1 | 1576 | 190 | 1427 | 89.2% | 52.5% | 66.1% | 76.5% |
| V2 | 2183 | 253 | 820 | 89.6% | 72.7% | 80.3% | 84.4% |
| V3 public | 2202 | 265 | 801 | 89.3% | 73.3% | 80.5% | 84.5% |
| V3 combined | 2350 | 265 | 653 | 89.9% | 78.3% | 83.7% | 86.7% |
| V4 | 2399 | 245 | 604 | 90.7% | 79.9% | 85.0% | 87.7% |
| V4B | 2452 | 222 | 551 | 91.7% | 81.7% | 86.4% | 88.8% |
| Independent | 2471 | 289 | 532 | 89.5% | 82.3% | 85.8% | 88.1% |
| Independent retrained | 2342 | 166 | 661 | 93.4% | 78.0% | 85.0% | 88.0% |
| V5 | 2436 | 169 | 567 | 93.5% | 81.1% | 86.9% | 89.3% |
| V6 | 2595 | 192 | 408 | 93.1% | 86.4% | 89.6% | 91.3% |
| V6B | 2595 | 192 | 408 | 93.1% | 86.4% | 89.6% | 91.3% |
| V7 | 2630 | 214 | 373 | 92.5% | 87.6% | 90.0% | 91.5% |
| V8 | 2673 | 231 | 330 | 92.0% | 89.0% | 90.5% | 91.8% |
| V9 neural control | 2551 | 144 | 452 | 94.7% | 84.9% | 89.5% | 91.3% |
| V9 neural | 2627 | 126 | 376 | 95.4% | 87.5% | 91.3% | 92.7% |
| V9 hybrid | 2768 | 195 | 235 | 93.4% | 92.2% | 92.8% | 93.7% |
| V10 neural control | 2810 | 276 | 193 | 91.1% | 93.6% | 92.3% | 93.2% |
| V10 neural | 2798 | 247 | 205 | 91.9% | 93.2% | 92.5% | 93.4% |
| V10 hybrid | 2801 | 182 | 202 | 93.9% | 93.3% | 93.6% | 94.4% |

For comparability, the earlier 6,259-message routing results are retained under priorV10. The V9 chat summary transcribed some legacy rows incorrectly. On that earlier denominator the recorded precision, recall and routing accuracy are 89.3%, 80.2%, 87.6% for V3 combined, 92.9%, 88.4%, 92.2% for V6, and 92.2%, 89.4%, 92.3% for V7. The frozen reports agree on historical scores.

### Original references

On the 144 Swift fixtures, V10 recovered 50 of 51 priced single lines and marked 10 of 75 expected holds ready. V9 recovered 51 and marked nine ready. Both missed all 16 multi-line purchases as complete transactions, with V10 marking three ready and V9 four. Both copied 193 of 208 single numeric prices on previous public examples. V10 marked zero of 348 missing-price cases ready, down from one. These are offline fixture replays. No iPhone inference or device performance was measured.

## Implementation and verification

The in-house C++17 network uses learned word, character, shape, position and neighboring-number features, three width-40 convolution stages with dilations 1, 2 and 4, and pooled sentence context. The second and third layers have residual paths. It jointly learns a local and global eight-way numerical classifier, personal and bill pointers, an item start/end and interior model, and sentence decisions. Empty field alternatives are trained. The span search allows up to 12 tokens including product IDs. Monetary positions cannot overlap the item or each other. The single-number guard still holds a message containing both a product number and a price. Training uses 15 epochs with mini-batch AdaGrad for each of two seeds. Only fully supported targets contribute to each supervised loss.

Of the 101 public10 annotated item spans, 19 were unavailable or ambiguous for V9 training alignment and four for V10. For the 244 blind10 item references this fell from 16 to zero. Better representation helps, but it does not establish that the model selects the right phrase.

All 83 tests passed. A second training run reproduced both vocabularies and all four weight files byte for byte. A clean checkout regenerated the same evaluation and six CSVs without the independent submission. Browser and Python matched on all 9,301 V9 and V10 decisions, top labels, event flags, eligibility flags, reasons and offsets, plus 810 raw numerical role assignments. Chromium was tested offline by loading the HTML in memory. Desktop and mobile widths were checked.

## Recommendation

Keep V9 as the benchmark for complete transactions. Evaluate V10 role and item predictions as review aids. Next collect original conversational entries with explicit, separately reviewed personal prices and group shares. Obtain independent human labels for alternate valid item spans and eligibility. Keep the strict literal score and report semantic agreement separately. Freeze new author-held-out cases before experimenting with any revised gate. Prioritize preventing a bill from becoming a personal payment.

## Protocol before fitting

Keep the V9 contract. A correct proposal requires an eligible expense and all fields copied exactly from the message. A wrong field costs both a false proposal and a missed correct answer. Correct holds contribute to accuracy only. Target 98% or higher for precision, recall, F1 and accuracy with 99% as the stretch goal. Retain the previous amount-notation guard. All findings are offline research. No automatic recording or app changes.

* Source additional free English writing with public author and license records. Exclude previous credited public authors and posts wherever identifiers permit. Group new excerpts by network account or profile using the frozen V9 65/15/20 split. Check IDs and canonical, token and number-masked duplicates across generations. Report the surviving counts. Public authorship is inferred from dates and source context. Labels supplied by AI are provisional.
* Keep a separate synthetic blind test by an independent writer. No training from evaluation messages. No inspection of new test wording, predictions or outcomes for model selection. Freeze weights, recipes and scoring in Git before running the new tests.
* Train a numerical role classifier and an item span extractor with a shared neural encoder. Distinguish personal payment, group bill, quantity, time, identifier, rate, estimate and other. Enable numbers in item names while prohibiting overlap with selected monetary fields. Use training-only synthetic contrasts to fill role gaps. No market-specific lexicons.
* Compare paired neural models with and without the new public training partition, using the same settings and training seeds. Select a separate hybrid using development data only. Prefer the smallest shortfall below 98% across precision, recall and accuracy, including disposition and exact payload errors. Keep the frozen variants even when earlier versions win.
* Replay earlier versions and datasets with their original task definitions. Score original price and Swift fixtures, event detection, eligibility, field extraction and exact proposals where labeled. Compare every classifier with a common downstream extractor as a separate routing experiment. Score eight-way numerical role classification only where full annotations exist. For legacy extractors, compare their selected personal and group amounts against a shared three-way projection. Keep development results separate.

### Development decisions at freeze

Combined the two public development sets for threshold selection so that five eligible examples in the newest set would not drive the decision. The final hybrid weights V10 and V9 by 40/60 for intent and 60/40 for expense recognition. Field votes use 45% V9 for items and 20% for money. The numeric role factor has exponent two. After enforcing compatible spans and the V9 guard, eligibility combines 25% V10 clear-reason evidence with 75% V9 eligibility. Its 0.13 cutoff has no probability interpretation. On the two public development sets together this returned 18 exact proposals out of 26, with 29 eligible. Also reserve a secondary blind AI reading of the public test for measuring annotation disagreement after freeze. It will have no bearing on selection or the original reference labels.
