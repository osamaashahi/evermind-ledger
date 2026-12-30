# Evermind Intelligence V5

**Keep V5 in research.** Across all 3,364 earlier messages, V5 sent 83 nonpurchases to verification, down from 108 with V4B. It caught 1,160 of 1,312 purchases, one fewer. On the only new blind test, purchase precision reached 98.1% but recall was 81.8%. The 98–99% goal remains open. No model in this comparison can authorize a ledger write.

[Full results](../Intelligence/Results/v5_evaluation.json) · [Grouped validation](../Intelligence/Results/v5_cv.json) · [Training and offline lab](../Intelligence/V5/README.md) · [Frozen weights and cutoff](https://github.com/osamaashahi/evermind-ledger/commit/e84f7fb) · [Original protocol](#protocol-before-fitting)

## New blind test

The 477 messages were authored by AI separately from the training and development writers. They contain 192 purchases and 285 other messages. They test generalization to different phrasing from the same model family. They cannot measure performance on real users. The weights, 0.52 cutoff and selection procedure were committed before this evaluation. All 477 labels were kept as written.

| Model | Cutoff | Found | False | Missed | Precision | Recall | Routing accuracy | Intent accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V1 | 0.55 | 92 | 9 | 100 | 91.1% | 47.9% | 77.1% | 70.2% |
| V2 | 0.65 | 153 | 7 | 39 | 95.6% | 79.7% | 90.4% | 86.8% |
| V3 public | 0.75 | 148 | 6 | 44 | 96.1% | 77.1% | 89.5% | 86.0% |
| V3 combined | 0.75 | 161 | 6 | 31 | 96.4% | 83.9% | 92.2% | 87.8% |
| V4 | 0.7 | 154 | 6 | 38 | 96.2% | 80.2% | 90.8% | 89.3% |
| V4B | 0.7 | 157 | 6 | 35 | 96.3% | 81.8% | 91.4% | 89.9% |
| Independent | 0.5831 | 161 | 4 | 31 | 97.6% | 83.9% | 92.7% | 87.8% |
| Retrained | 0.5831 | 151 | 4 | 41 | 97.4% | 78.6% | 90.6% | 88.1% |
| V5 | 0.52 | 157 | 3 | 35 | 98.1% | 81.8% | 92.0% | 89.3% |

- V5 correctly referred 157 of 160 predicted purchases. It prevented four of V4B’s false referrals and introduced one. Only five negative decisions differed, giving a two-sided exact paired p-value of 0.375. The observed reduction from six to three could plausibly be sampling variation.
- The two models caught the same number of purchases. V5 gained 11 and lost 11. It got 439 of 477 purchase-versus-other decisions and 426 of 477 top intent labels right. V4B got three more intent labels right.
- If each message were independent, an illustrative 95% Wilson interval would be 94.6–99.4% for precision and 75.7–86.6% for recall. Shared writing patterns weaken that assumption. Precision also changes with the share of incoming messages that are purchases.
- At least 189 purchases and at most three false referrals at that count would give 98% recall and precision here. That requires 32 more purchases. Only seven of the 35 misses ranked purchase first. With the ranking fixed, even removing the threshold entirely caps recall at 164 of 192, or 85.4%.

**Reading the tables.** Found and false count referrals to verification. A purchase sent to review counts as missed. Routing accuracy measures purchase versus everything else, so an abstention on a nonpurchase counts as a correct hold. Intent accuracy measures the top choice among ten labels before abstention. The independent entry is the original submitted classifier. Retrained is that architecture on the same data as V4B, with the submitted threshold. Scores are uncalibrated. Comparing different cutoffs alone cannot establish which model is better.

## Historical benchmark

These ten earlier sets contain 1,059 purchases and 1,649 nonpurchases. The improvement target was **at least 954 purchases and at most 72 false referrals**. V5 exceeded the purchase floor by three but missed the false referral target by three. To reach 98% on both measures would take at least 1,038 purchases with at most 21 false referrals at that count.

| Model | Cutoff | Found | False | Missed | Precision | Recall | Routing accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V1 | 0.55 | 690 | 82 | 369 | 89.4% | 65.2% | 83.3% |
| V2 | 0.65 | 867 | 109 | 192 | 88.8% | 81.9% | 88.9% |
| V3 public | 0.75 | 883 | 113 | 176 | 88.7% | 83.4% | 89.3% |
| V3 combined | 0.75 | 920 | 131 | 139 | 87.5% | 86.9% | 90.0% |
| V4 | 0.7 | 946 | 115 | 113 | 89.2% | 89.3% | 91.6% |
| V4B | 0.7 | 954 | 96 | 105 | 90.9% | 90.1% | 92.6% |
| Independent | 0.5831 | 988 | 155 | 71 | 86.4% | 93.3% | 91.7% |
| Retrained | 0.5831 | 942 | 78 | 117 | 92.4% | 89.0% | 92.8% |
| V5 | 0.52 | 957 | 75 | 102 | 92.7% | 90.4% | 93.5% |

Compared with V4B, V5 prevented 33 false referrals and introduced 12, a net reduction of 21.9% (paired p = 0.00246). It recovered 36 purchases and lost 33. The original independent model caught 31 more purchases than V5 with 80 additional false referrals. The historical data informed the research, so these paired tests are descriptive. Sources can also share authors or templates.

## All previous evaluations

This adds the 300 V4 and 356 V4B blind messages to the historical benchmark once each. The 477 new cases and all development messages remain separate. Binary-only fixtures preclude ten-class accuracy for this aggregate. On the four prior groups covering all ten intents (1,991 messages), V5 top-label accuracy was 89.8% versus 88.2% for V4B.

| Model | Cutoff | Found | False | Missed | Precision | Recall | Routing accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V1 | 0.55 | 794 | 95 | 518 | 89.3% | 60.5% | 81.8% |
| V2 | 0.65 | 1045 | 125 | 267 | 89.3% | 79.6% | 88.3% |
| V3 public | 0.75 | 1054 | 128 | 258 | 89.2% | 80.3% | 88.5% |
| V3 combined | 0.75 | 1124 | 145 | 188 | 88.6% | 85.7% | 90.1% |
| V4 | 0.7 | 1151 | 127 | 161 | 90.1% | 87.7% | 91.4% |
| V4B | 0.7 | 1161 | 108 | 151 | 91.5% | 88.5% | 92.3% |
| Independent | 0.5831 | 1197 | 165 | 115 | 87.9% | 91.2% | 91.7% |
| Retrained | 0.5831 | 1130 | 85 | 182 | 93.0% | 86.1% | 92.1% |
| V5 | 0.52 | 1160 | 83 | 152 | 93.3% | 88.4% | 93.0% |

V5 prevented 39 incorrect referrals and introduced 14 compared with V4B, a net 23.1% reduction (paired p = 0.00080). It recovered 46 purchases and lost 47. Recall fell on ledger fixtures, additional Tatoeba, Stack Exchange, hardware descriptions and both earlier blind tests. The earlier mobile and everyday subsets also lost purchases. V5 fails the stricter no-loss-by-source requirement.

## What changed during training

V4B and the retrained classifier each learned from the same 12,332 messages. V5 combines their scores using a weighted geometric mean, 25% V4B and 75% retrained, then normalizes. A separate model distinguishes purchase, unclear messages, other payers, quotes and miscellaneous messages. When it favors a rival, V5 reduces the purchase score in proportion to the disagreement and adds the difference to the rival. It cannot increase the purchase score. No product, country, currency or answer list is used.

The specialist uses 9,017 eligible base messages and 3,012 eligible additions. The [development comparison](../Intelligence/Results/v5_validation.json) tried 108 configurations with 90 cutoffs each. The first training round informed one further study of rates, shared costs and mixed actions. This tuning makes the three development sets unsuitable as independent tests. The winning configuration caught 321 of 354 purchases, with 28 false referrals from 784 negatives. It met all three floors (80, 107 and 131). The best blend selected without the specialist caught 320 with 37 false referrals.

### Did the specialist pay for itself?

Each cell shows purchases found / false referrals. The middle row isolates the specialist at identical weights and threshold. These are diagnostics. The final choice remains frozen.

| Configuration | Historical | All prior | V5 blind |
| --- | ---: | ---: | ---: |
| Best simple blend selected on development, 0.50 | 990 / 98 | 1,200 / 108 | 159 / 5 |
| V5 blend with specialist removed, 0.52 | 990 / 97 | 1,201 / 108 | 162 / 5 |
| Frozen V5, 0.52 | 957 / 75 | 1,160 / 83 | 157 / 3 |

The specialist suppressed 25 false and 41 correct referrals across earlier cases. In the new test it prevented two false referrals but suppressed five purchases. The blend without the specialist had better routing accuracy on both. The improvement in false positives is real on these earlier messages, and it has a measurable recall cost relative to the blend.

### Grouped cross-validation

Five folds held seed families, paired examples, public publishing accounts and normalized duplicates together. All vocabulary fitting and weight training were repeated inside each fold. The 12,332 held-out predictions comprise 4,964 purchases and 7,368 other messages. These results measure performance within the training sources. They are separate from the historical and blind tests.

| Fit | Found | False | Precision | Recall | Intent accuracy |
| --- | ---: | ---: | ---: | ---: | ---: |
| V4B recipe | 4,538 | 516 | 89.8% | 91.4% | 87.5% |
| Retrained | 4,468 | 432 | 91.2% | 90.0% | 88.4% |
| V5 with extra specialist data | 4,606 | 427 | 91.5% | 92.8% | 89.7% |

At matched training size the independent architecture lost 70 purchases and avoided 84 false referrals versus the V4B fit. V5 caught more purchases with fewer false referrals in each of the five folds versus V4B. The specialist saw its separate training additions in every fold, so the last row does not isolate architecture. Similar language can remain even with no exact group leaks.

## Error review and next experiment

- **Unclear item.** “Add 16 to my expenses” and “That went on my credit card as well” were falsely referred. “Got an email about a $25 introductory facial” was a quote. These are all three blind false referrals. Of the 83 prior false referrals, 34 were labeled unclear and 28 had purchase scores of at least 0.90.
- **Inconsistent task definitions.** Training marked “Two coffees $8 each” as unclear. The unseen writer counted “Bought 3 pairs of socks at $4 each” as a purchase. A rate can be explicit even when a verified transaction total is missing. Fifteen of the 35 missed purchases had unclear as the top label. Some misses involve shared bills or multiple amounts. Changing these labels after evaluation would overstate improvement.
- **Original Mac examples.** V5 recognized the coffee question (R004). It still referred “I bought two cartons for 30” (R005) despite the missing item, and abstained on “I saw bread for 3 but paid 7 for tea” (R006). Each classifier gets only the current text. It produces no amounts. The earlier Apple generation of 45 cannot be explained by this test.
- **Next step.** Label two decisions independently. First, did the speaker actually make a purchase? Second, do we have the payer, item and an unambiguous amount needed to propose a specific record? Keep positive intent visible with a targeted question when evidence is incomplete. Use the simpler blend as a recall comparison, retain V5 as a precision comparison, and test both on new independently labeled human messages. Measure missing purchases, incorrect proposed amounts, unnecessary questions and wrong ledger writes separately. Leave already opened tests as regressions.

## All datasets

Each model cell shows **purchases found / false referrals**. Pos / neg gives the available purchases and other messages. A dash means the class is absent. Single-class samples cannot estimate precision on mixed traffic. Earlier public labels are provisional and the source mix differs from real personal ledgers. See [V3 sources](IntentV3.md) and [V4 test history](IntentV4.md).

| Dataset | Pos / neg | V1 | V2 | V3 public | V3 combined | V4 | V4B | Independent | Retrained | V5 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V2 synthetic | 103 / 212 | 51 / 7 | 84 / 14 | 82 / 14 | 85 / 7 | 87 / 10 | 89 / 9 | 89 / 5 | 86 / 2 | 91 / 4 |
| Earlier synthetic | 260 / 760 | 156 / 17 | 220 / 31 | 214 / 31 | 233 / 36 | 233 / 37 | 239 / 36 | 242 / 39 | 232 / 28 | 242 / 33 |
| Ledger fixtures | 69 / 75 | 52 / 13 | 57 / 17 | 63 / 22 | 63 / 21 | 64 / 22 | 64 / 20 | 66 / 23 | 64 / 20 | 61 / 17 |
| CLINC150 | 0 / 85 | — / 0 | — / 0 | — / 0 | — / 1 | — / 0 | — / 1 | — / 0 | — / 0 | — / 1 |
| Held-out project owners | 147 / 0 | 82 / — | 127 / — | 146 / — | 146 / — | 146 / — | 146 / — | 147 / — | 146 / — | 147 / — |
| Public language | 400 / 400 | 319 / 37 | 336 / 37 | 327 / 38 | 333 / 58 | 353 / 39 | 349 / 25 | 375 / 77 | 358 / 20 | 354 / 15 |
| Additional Tatoeba | 35 / 0 | 14 / — | 24 / — | 30 / — | 31 / — | 33 / — | 33 / — | 34 / — | 26 / — | 32 / — |
| Stack Exchange | 38 / 0 | 11 / — | 14 / — | 16 / — | 23 / — | 24 / — | 27 / — | 29 / — | 24 / — | 24 / — |
| Hardware descriptions | 7 / 0 | 5 / — | 5 / — | 5 / — | 6 / — | 6 / — | 7 / — | 6 / — | 6 / — | 6 / — |
| NLU++ banking | 0 / 117 | — / 8 | — / 10 | — / 8 | — / 8 | — / 7 | — / 5 | — / 11 | — / 8 | — / 5 |
| V4 blind | 120 / 180 | 54 / 1 | 83 / 4 | 83 / 3 | 94 / 4 | 94 / 4 | 97 / 5 | 101 / 3 | 91 / 2 | 96 / 2 |
| V4B blind | 133 / 223 | 50 / 12 | 95 / 12 | 88 / 12 | 110 / 10 | 111 / 8 | 110 / 7 | 108 / 7 | 97 / 5 | 107 / 6 |
| V5 blind | 192 / 285 | 92 / 9 | 153 / 7 | 148 / 6 | 161 / 6 | 154 / 6 | 157 / 6 | 161 / 4 | 151 / 4 | 157 / 3 |

### Overlapping subsets

The first four rows partition Earlier synthetic. The final two cover the purchase side of Public language. None add new test messages.

| Dataset | Pos / neg | V1 | V2 | V3 public | V3 combined | V4 | V4B | Independent | Retrained | V5 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Challenge | 24 / 216 | 17 / 3 | 20 / 6 | 20 / 9 | 23 / 9 | 22 / 11 | 22 / 10 | 24 / 11 | 23 / 9 | 23 / 10 |
| Mobile | 26 / 234 | 15 / 6 | 22 / 16 | 23 / 15 | 23 / 19 | 22 / 19 | 23 / 17 | 24 / 16 | 24 / 13 | 22 / 16 |
| Everyday | 80 / 180 | 54 / 5 | 65 / 2 | 66 / 3 | 71 / 4 | 71 / 3 | 76 / 6 | 73 / 6 | 67 / 5 | 73 / 5 |
| Pairs | 130 / 130 | 70 / 3 | 113 / 7 | 105 / 4 | 116 / 4 | 118 / 4 | 118 / 3 | 121 / 6 | 118 / 1 | 124 / 2 |
| Language with price | 52 / 0 | 29 / — | 39 / — | 41 / — | 43 / — | 49 / — | 45 / — | 49 / — | 43 / — | 47 / — |
| Language without price | 348 / 0 | 290 / — | 297 / — | 286 / — | 290 / — | 304 / — | 304 / — | 326 / — | 315 / — | 307 / — |

### Development only

| Dataset | Pos / neg | V1 | V2 | V3 public | V3 combined | V4 | V4B | Independent | Retrained | V5 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Original | 85 / 313 | 43 / 3 | 77 / 4 | 72 / 3 | 80 / 4 | 80 / 4 | 75 / 8 | 82 / 3 | 77 / 1 | 80 / 1 |
| V4 extra | 120 / 208 | 56 / 21 | 93 / 22 | 89 / 21 | 97 / 22 | 103 / 16 | 107 / 15 | 108 / 24 | 105 / 8 | 107 / 8 |
| V5 validation | 149 / 263 | 59 / 19 | 108 / 26 | 105 / 28 | 124 / 23 | 123 / 19 | 131 / 25 | 121 / 25 | 122 / 19 | 134 / 19 |

## Protocol before fitting

The user target is 98–99% precision, recall and accuracy. Report the three separately. Measure both binary purchase routing accuracy and ten-way top-label accuracy where labels permit. Precision measures what fraction of purchase referrals are valid. Recall measures what fraction of purchases are referred, including purchases without a stated price. An abstained purchase is a miss. No classifier writes money.

1. Compare V1, V2, V3 public, V3 combined, V4, V4B and the original independent classifier at frozen thresholds. Preserve all ten earlier groups, both prior blind tests, all six existing subsets and both development sets. Report the 2,708 historical cases once and show the two later samples separately. Do not count subgroup or development rows in the test totals.
2. Retrain the submitted three-seed architecture on exactly the 12,332 V4B examples. Use its original 0.5831 operating point for this data-only control. Compare with V4B on the same data using five grouped folds. Keep seed families, related training pairs, number-masked duplicates and public publishing accounts together. Refit all vocabulary and weights inside each fold. Do not select thresholds from the held-out test groups.
3. Investigate an additional specialist trained on ambiguous items, amounts and other payers. Evaluate learned combinations with the two base models. Use only training and development for selection. Compare with unchanged V4B and the retrained independent architecture. Retain any failed comparison. Use no answer lists, region checks, transaction rules or third-party libraries.
4. Reserve a new mixed test from an isolated writer before selection. Reserve extra development text from a separate writer. Both are AI-written, from the same model family, and cannot establish performance on human messages. Reject exact or normalized overlaps. Freeze the final model and threshold in Git before scoring old tests or inspecting new blind predictions.
5. For selection, require at least the V4B true purchase count on each development set and the original 80-of-85 floor. Seek the fewest total false referrals, then more purchases, then higher ten-label accuracy. If no candidate clears the floors report that and minimize the total shortfall first. Also show whether the stronger recall of the original independent classifier was retained.
6. The historical improvement check is at least 25% fewer false referrals than V4B with no loss of purchase count, at most 72 false referrals and at least 954 purchases. Also compare with the strongest historical recall of 988. A stricter check requires no drop on any purchase-bearing group. Report paired gains and losses and the exact two-sided paired test on negatives. The historical results informed the research question. Only the new blind set is fresh for V5. A small p-value on the old examples alone cannot establish usefulness in deployment.

Keep the app, storage and accounting verification unchanged. Save code, weights, data lineage and research results as checkpoints. Keep the supplied third-party ZIP and its original programs outside Git.

### Specialist and test isolation

The two base classifiers use identical inputs. The additional specialist will train on hard negatives and real purchase labels from the training partition, plus separately authored synthetic contrasts. Its extra examples make it a test of the whole procedure. It is excluded from the matched two-model comparison. Test its effect against a blend with no specialist, including on development. Learn from word order, item context and the positions of number spans without looking up merchants, products or answers. No features use row identifiers.

A new writer supplied 480 test messages. Three collided with existing messages after normalization. The 477 retained inputs contain 192 purchases and 285 negatives. A different writer supplied 420 development messages of which 412 were kept. Both writers worked independently from the repository. Screen overlaps with case and punctuation ignored, with model tokens after numeric masking, and with both number masking and punctuation removal.

### Development amendment before V5 evaluation

Of 38 blends using the first specialist, the best eligible model without it caught 320 of 354 development purchases with 37 false referrals. The best with it caught 318 with 39 false referrals. Error review on development showed persistent ambiguity over quantities and rates, mixed actions and the speaker’s share. All test outcomes remain closed for V5.

Run one additional specialist experiment with the same five classes and features, adding original AI-written pairs on price basis, mixed actions, payer and settlement language. Check all new pairs for overlap first. Besides the original conditional pooling, test a limited alternative that only downweights purchase when the specialist favors another explanation. Keep all initial candidates, the original objective, the three recall floors, both base models and every evaluation partition unchanged. This is the final selection round. Report the no-specialist and specialist results even when rejected.
