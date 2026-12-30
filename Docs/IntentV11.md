# V11 joint transaction extraction and verification

[Reproduction and offline tools](../Intelligence/V11/README.md) · [All datasets](../Intelligence/Results/v11_evaluation.json) · [Development sweep](../Intelligence/Results/v11_validation.json) · [Errors and second reading](../Intelligence/Results/v11_diagnostics.json)

**Retain V9 as the exact-proposal benchmark and keep user confirmation.** V11 hybrid returned seven fewer incorrect proposals at the cost of six correct purchases. Its F1 was 83.0% against 83.1% for V9. It improved individual fields, especially group totals. None of the models qualified for automatic recording.

## Exact transactions

The ten fully labeled test groups have 3,182 messages, of which 789 call for a proposal. A correct proposal requires eligibility and exact item, personal amount and shared total strings. A wrong payload on a qualifying message counts as a miss and a false proposal, with a single accuracy error. Correct holds contribute only to accuracy. The original 3,036-message benchmark remains available as allLayered10. Appending 146 new public cases changes the historical models' pooled scores.

| Model | Correct | False | Missed | Precision | Recall | F1 | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V7 | 605 | 179 | 184 | 77.2% | 76.7% | 76.9% | 91.2% |
| V8 | 646 | 172 | 143 | 79.0% | 81.9% | 80.4% | 92.3% |
| V9 neural control | 619 | 140 | 170 | 81.6% | 78.5% | 80.0% | 92.4% |
| V9 neural | 639 | 129 | 150 | 83.2% | 81.0% | 82.1% | 93.3% |
| V9 hybrid | 657 | 136 | 132 | 82.8% | 83.3% | 83.1% | 93.6% |
| V10 neural control | 643 | 168 | 146 | 79.3% | 81.5% | 80.4% | 92.7% |
| V10 neural | 636 | 164 | 153 | 79.5% | 80.6% | 80.1% | 92.5% |
| V10 hybrid | 647 | 133 | 142 | 82.9% | 82.0% | 82.5% | 93.5% |
| V11 joint control | 653 | 152 | 136 | 81.1% | 82.8% | 81.9% | 93.1% |
| V11 joint | 648 | 136 | 141 | 82.7% | 82.1% | 82.4% | 93.4% |
| V11 joint + checker | 653 | 147 | 136 | 81.6% | 82.8% | 82.2% | 93.2% |
| V11 hybrid | 651 | 129 | 138 | 83.5% | 82.5% | 83.0% | 93.6% |

V11 proposed 780 records. Of those, 651 were exact, 64 returned the wrong item on a qualifying message, and 65 were ineligible. In two cases the model proposed the whole group bill as a personal payment. V9 also did this twice, V10 four times. V11 returned a payment where the reference had no personal amount 39 times, down from 48 with V9.

The V11 precision and recall Wilson 95% intervals are 80.7–85.9% and 79.7–85.0%, conditional on the labels and an assumption of independent cases. For 98% recall we need at least 774 correct purchases. At that count 98% precision permits at most 15 false proposals. For 99% the corresponding counts are 782 and seven. Both thresholds are well outside the results observed here.

### What changed

* Compared with V9, V11 recovered 23 exact purchases but lost 29. Of the 29, eight were missed at expense recognition, seven were held and 14 returned a different item. On ineligible messages it corrected 28 false proposals and introduced 21.
* With the same joint settings, including the new public data removed 16 false proposals and lost five correct purchases. F1 rose from 81.9% to 82.4%. On the fresh public test it removed one false proposal and lost one correct purchase. That small sample cannot establish a generalization gain.
* At fixed hybrid cutoffs the checker added two correct proposals **and two incorrect proposals** compared with switching it off (649 correct, 127 false). The separately tuned joint-plus-checker model raised its threshold from 0.09 to 0.10 as well as enabling the checker. It is a different comparison. Removing the prior models at fixed hybrid cutoffs returned 645 correct and 134 false.
* On the earlier nine fully labeled groups V11 returned 647 correct and 120 false, compared with 653 and 122 for V9. Five of the seven fewer false proposals on the expanded benchmark came from the new test set.

### Where recall is lost

Each qualifying message is counted at the first failed stage. An outranked item lost to another candidate, including cases subsequently held below threshold. The final-output counts above use the actual decision.

| Model | Unsafe number | Absent from top five | Event missed | Outranked | Below cutoff | Correct |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| V11 joint control | 14 | 10 | 23 | 67 | 22 | 653 |
| V11 joint | 14 | 11 | 31 | 65 | 20 | 648 |
| V11 joint + checker | 14 | 11 | 31 | 65 | 15 | 653 |
| V11 hybrid | 14 | 11 | 30 | 65 | 18 | 651 |

Even a perfect choice among the current hybrid candidates could recover at most 764 of 789 purchases, or 96.8%, with the number guard and shortlist fixed. No change to the final threshold can reach 98%. Of the 64 incorrect items actually proposed, 31 predictions were shorter substrings of the reference and 20 contained the reference. The other 13 had neither relationship. This is a case-sensitive diagnostic on cases.csv, restricted to eligible and proposed rows in the ten test groups. Partial strings still fail the exact score.

### Proposal F1 by test set

V9 through V11 use hybrid results here. The final three rows are overlapping aggregates.

| Test | Messages | Eligible | V7 | V8 | V9 | V10 | V11 hybrid |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| archive | 127 | 36 | 52.5% | 58.5% | 71.4% | 71.4% | 70.6% |
| blind10 | 411 | 130 | 80.6% | 91.0% | 84.6% | 84.2% | 83.1% |
| blind6 | 437 | 104 | 77.6% | 77.5% | 79.4% | 76.5% | 81.0% |
| blind6b | 381 | 112 | 80.2% | 82.9% | 84.8% | 80.7% | 82.4% |
| blind7 | 387 | 109 | 82.0% | 85.0% | 89.8% | 89.3% | 86.1% |
| blind8 | 420 | 116 | 89.9% | 92.5% | 93.3% | 93.2% | 92.4% |
| blind9 | 427 | 128 | 82.9% | 86.9% | 89.6% | 89.6% | 92.2% |
| public10 | 207 | 12 | 0.0% | 21.4% | 30.8% | 25.0% | 18.2% |
| public11 | 146 | 12 | 13.8% | 12.1% | 26.7% | 44.4% | 32.0% |
| public9 | 239 | 30 | 36.1% | 37.1% | 53.3% | 56.1% | 60.7% |
| allLayered10 | 3036 | 777 | 78.1% | 81.8% | 84.1% | 83.1% | 83.8% |
| allLayered11 | 3182 | 789 | 76.9% | 80.4% | 83.1% | 82.5% | 83.0% |
| allPublic11 | 719 | 90 | 33.3% | 37.8% | 52.7% | 56.2% | 55.0% |

## Fresh public test

| Model | Correct | False | Missed | Precision | Recall | F1 | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V9 hybrid | 4 | 14 | 8 | 22.2% | 33.3% | 26.7% | 87.0% |
| V10 hybrid | 6 | 9 | 6 | 40.0% | 50.0% | 44.4% | 91.1% |
| V11 joint control | 6 | 9 | 6 | 40.0% | 50.0% | 44.4% | 91.8% |
| V11 joint | 5 | 8 | 7 | 38.5% | 41.7% | 40.0% | 91.1% |
| V11 joint + checker | 5 | 8 | 7 | 38.5% | 41.7% | 40.0% | 91.1% |
| V11 hybrid | 4 | 9 | 8 | 30.8% | 33.3% | 32.0% | 90.4% |

V11 extracted exactly three of eleven eligible written purchases and the only eligible spoken one. It produced eight incorrect written proposals and one incorrect spoken proposal. Across all four public tests, V11 returned 47 exact and 34 incorrect proposals, V9 returned 49 and 47, and V10 returned 50 and 38. V10 led the three hybrids in pooled public F1. Estimates from these small selected samples are imprecise. Across 4,000 resamples of the 131 new author and speaker groups, the V11 minus V9 exact F1 difference had a percentile interval from −22.8 to +33.3 percentage points.

The independent AI reader saw only IDs and messages. Of 12 primary and ten secondary eligible judgments, nine messages were eligible under both readings and eight also had identical spans. For instance, V11P0224 has a longer route-specific item in one reading. Scoring against the second reading gives V11 four correct proposals and nine false, with recall rising to 40% because the reader required fewer purchases. We kept all original labels. Neither reading establishes human agreement.

## Field accuracy and safety

These F1 scores count extracted fields across the 3,182 messages, including records requiring review. Full record requires a detected expense and all three fields, regardless of the proposal decision. Role accuracy compares final assignments of personal payment, shared bill and other at annotated numeric positions.

| Model | Item F1 | Paid F1 | Bill F1 | Full record F1 | Role accuracy |
| --- | ---: | ---: | ---: | ---: | ---: |
| V9 hybrid | 81.5% | 90.8% | 73.0% | 75.9% | 91.9% |
| V10 hybrid | 82.4% | 92.1% | 70.0% | 77.3% | 93.1% |
| V11 joint control | 81.3% | 92.5% | 70.8% | 76.6% | 93.2% |
| V11 joint | 82.4% | 92.0% | 70.9% | 77.6% | 93.1% |
| V11 joint + checker | 82.4% | 91.9% | 70.9% | 77.5% | 93.0% |
| V11 hybrid | 82.8% | 92.5% | 76.9% | 78.3% | 93.5% |

V11 recognized 1,605 of 1,687 reported expenses, with 75 false detections (95.5% precision, 95.1% recall). The eligibility decision alone was 91.7% precise with 90.6% recall. Its 95.6% binary accuracy hides the 64 wrong items on eligible messages.

The raw eight-way role head fell from V10's 80.5% to 78.4% on the 421 blind10 numbers and from 73.5% to 63.6% on the 264 public10 numbers. The V11 passages carry field annotations only. View the original eight-way tests separately from final monetary role assignments.

In the 144 Swift regression fixtures, V11 matched 50 of 51 single priced lines, marked nine of 75 expected holds ready and failed to fully capture all 16 multi-line purchases. Three multi-line cases were marked ready. The old public price benchmark yielded 197 of 208 exact single numeric prices and zero ready decisions on 348 missing-price cases. These checks replayed fixtures offline. They do not establish on-device behavior.

## Purchase routing across versions

All 23 variants use their own cutoffs on 7,023 test messages in 23 groups. The nine development groups add 2,535 distinct messages and are excluded below. Here a correct result means purchase intent alone. Models before V7 have no native span output. A separate controlled comparison in the downloadable report substitutes their gate into the V11 hybrid. V6B shares V6 routing. Ten-class macro F1 in individual dataset views follows the historical convention of giving absent classes zero. A perfectly classified eight-class subset would therefore score 80% under that convention. This limitation does not apply to the binary F1 values below.

| Model | Correct | False | Missed | Precision | Recall | F1 | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V1 | 1590 | 196 | 1471 | 89.0% | 51.9% | 65.6% | 76.3% |
| V2 | 2205 | 263 | 856 | 89.3% | 72.0% | 79.8% | 84.1% |
| V3 public | 2223 | 273 | 838 | 89.1% | 72.6% | 80.0% | 84.2% |
| V3 combined | 2377 | 274 | 684 | 89.7% | 77.7% | 83.2% | 86.4% |
| V4 | 2432 | 255 | 629 | 90.5% | 79.5% | 84.6% | 87.4% |
| V4B | 2488 | 232 | 573 | 91.5% | 81.3% | 86.1% | 88.5% |
| Independent | 2503 | 299 | 558 | 89.3% | 81.8% | 85.4% | 87.8% |
| Independent retrained | 2371 | 173 | 690 | 93.2% | 77.5% | 84.6% | 87.7% |
| V5 | 2466 | 176 | 595 | 93.3% | 80.6% | 86.5% | 89.0% |
| V6 | 2629 | 201 | 432 | 92.9% | 85.9% | 89.3% | 91.0% |
| V6B | 2629 | 201 | 432 | 92.9% | 85.9% | 89.3% | 91.0% |
| V7 | 2665 | 224 | 396 | 92.2% | 87.1% | 89.6% | 91.2% |
| V8 | 2714 | 244 | 347 | 91.8% | 88.7% | 90.2% | 91.6% |
| V9 neural control | 2585 | 158 | 476 | 94.2% | 84.4% | 89.1% | 91.0% |
| V9 neural | 2671 | 134 | 390 | 95.2% | 87.3% | 91.1% | 92.5% |
| V9 hybrid | 2812 | 208 | 249 | 93.1% | 91.9% | 92.5% | 93.5% |
| V10 neural control | 2860 | 298 | 201 | 90.6% | 93.4% | 92.0% | 92.9% |
| V10 neural | 2847 | 271 | 214 | 91.3% | 93.0% | 92.2% | 93.1% |
| V10 hybrid | 2852 | 199 | 209 | 93.5% | 93.2% | 93.3% | 94.2% |
| V11 joint control | 2838 | 268 | 223 | 91.4% | 92.7% | 92.0% | 93.0% |
| V11 joint | 2819 | 236 | 242 | 92.3% | 92.1% | 92.2% | 93.2% |
| V11 joint + checker | 2819 | 236 | 242 | 92.3% | 92.1% | 92.2% | 93.2% |
| V11 hybrid | 2844 | 194 | 217 | 93.6% | 92.9% | 93.3% | 94.1% |

## What was trained

We [specified the protocol](https://github.com/osamaashahi/evermind-ledger/commit/7eba7f0), [trained controls](https://github.com/osamaashahi/evermind-ledger/commit/ca68740), [reserved the new test groups](https://github.com/osamaashahi/evermind-ledger/commit/716155a) and [froze the models, operating points and scoring code](https://github.com/osamaashahi/evermind-ledger/commit/7ba148a) before running the new tests. The research code uses Python and C++17 standard libraries. The existing app and ledger behavior are unchanged.

### Public writing and speech

| Source | Train | Dev | Test | Eligible in training | Eligible in test |
| --- | ---: | ---: | ---: | ---: | ---: |
| [Stack Exchange writing](../Intelligence/V11/Sources.md) | 346 | 90 | 124 | 27 | 11 |
| [Changelog transcripts](../Intelligence/V11/Dialog.md) | 108 | 21 | 22 | 6 | 1 |
| Combined | 454 | 111 | 146 | 33 | 12 |

We added 560 forum excerpts from 527 author groups and 151 spoken excerpts from 77 credited speaker groups. The writing consists of 269 questions, 166 answers and 125 comments. Dates through August 2021 and the community context support likely human authorship. All 45 eligible written expenses across the three partitions came from Travel and Bicycles. No one verified the writers, purchases or how participants would phrase entries in an expense app. The speech corpus includes commercial terms, subscriptions and quotations. It has only one eligible test purchase. The public data is selected for expense language and numerical ambiguity and cannot estimate app traffic or typical user accuracy.

The [credits](../Intelligence/V11/credits.csv) give author, source and license for each excerpt. Keep the accompanying CC BY-SA notices, changes, attributions and revision links with the data. The split key is a network account or profile digest for the forums and a speaker label digest for the podcasts, with no episode shared across partitions. Names and account IDs can change. A shared discussion, topic or editor can occur in more than one group. We checked identifiers, text, token and number-masked collisions against previous generations. All new primary labels and the separate blind reading are provisional AI annotations.

### Joint extractor and independent checker

The neural model starts from random weights. Three width-40 convolutional layers use dilations 1, 2 and 4. A new loss makes no expense, a review and all valid item and price pairs compete in one probability distribution on messages with a single number. Each candidate combines the item boundaries, interior tokens, payment position and four learned interactions between the item and price. The compatibility scores let a price influence which item is chosen. Additional losses train intent, expense recognition, eligibility, review reasons, monetary roles and field spans on available annotations. When a positive lacks unambiguous span labels the joint term is skipped. The two initializations run for 15 epochs each and their logits are averaged. Control and full arms use 24,648 and 25,102 training messages respectively. The control uses the full joint model's development settings, holding them fixed for the data comparison.

The checker receives the message and a proposed span. A separate sparse logistic model studies the boundaries, the surrounding words and a second view with the item replaced by a marker. It trains on 3,254 correct candidates, 9,676 incorrect item boundaries and 37,495 ineligible candidates. Several may come from the same message. It uses neither the neural scores nor credit metadata. This makes it a separate estimator trained on the same labels. It cannot supply an independent fact about whether a payment occurred.

Proposals must preserve a single safe numeric token and a nonoverlapping item. A price in a previous message cannot supply a missing number. Multi-number messages, including a price alongside a product ID, require review or a non-purchase decision. A message with no qualifying pair cannot generate a proposal. V11 ranks up to five pairs using its joint and item scores. The hybrid combines 76.5% joint evidence, 13.5% support from the V9 and V10 proposal scores and 10% checker score. Its separate event filter mixes 30% new and 70% prior evidence. The proposal cutoff of 0.14 is an operating point with no calibrated probability interpretation.

Selection used only the nine development groups, pooling public development to reduce sensitivity to tiny samples. The search minimizes the largest average shortfall relative to 98% across precision, recall and accuracy, then breaks ties using total shortfall and recall. The hybrid recovered 19 of 38 eligible public development examples and returned 18 incorrect proposals there. It is the prespecified comparison, even if another variant scores higher on a test. Older tests have informed research across versions. Treat them as regressions. The new author-held-out group is the fresh test.

## Verification and next decision

All 95 tests passed, including isolation of a price-free question following a quote. A second fit reproduced the four neural weight files, vocabularies, checker and development recipe. An independent checkout reproduced the evaluation JSON, diagnostics and six CSV exports byte for byte. Offline Chromium matched top label, decision, event, eligibility, reason and extracted offsets for V9, V10 and V11 on 9,558 messages, plus 810 eight-way number labels each for V10 and V11. The report check covered 659 views. No iPhone timing or hardware testing was performed.

Keep automatic writes disabled. Prioritize a separately human-reviewed collection of short expense entries and hard negatives with consistent rules for item boundaries. Require exact amount and payer evidence even if alternate item wording is later accepted. Before another fit, audit the 14 number-format exclusions and 11 missing candidates, measure candidate coverage on new held-out writers and train the checker on mistakes from out-of-fold model predictions. Retain the current strict test alongside any new measure. An item metric alone cannot establish financial safety.
