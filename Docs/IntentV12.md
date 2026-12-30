# V12 transaction candidates and verification

[Reproduce the comparison and offline tools](../Intelligence/V12/README.md) · [All scores](../Intelligence/Results/v12_evaluation.json) · [Error analysis](../Intelligence/Results/v12_diagnostics.json) · [Evaluation plan](../Intelligence/V12/Protocol.md)

**Use V12 hybrid as the new research benchmark. Keep user confirmation.** V12 returned nine more exact purchases and sixteen fewer incorrect proposals than V11 on the same 3,217 messages. Precision rose from 83.0% to 84.9% and recall from 82.3% to 83.4%. On the 35 fresh public messages, V12 found one fewer purchase than V11. Evidence for better generalization remains weak.

## Exact purchases

Of 3,217 messages in eleven fully labeled test groups, 803 require a proposal. A purchase counts only when the model proposes it with the exact item, personal amount and shared total. An incorrect record for an eligible purchase counts as a false proposal and a miss, with one accuracy error. Correct holds count toward accuracy. All versions below use the same cases. Older tests have informed successive versions, so use them for regression testing. Only public12 is new.

| Model | Correct | False | Missed | Precision | Recall | F1 | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V7 | 609 | 187 | 194 | 76.5% | 75.8% | 76.2% | 90.9% |
| V8 | 654 | 180 | 149 | 78.4% | 81.4% | 79.9% | 92.1% |
| V9 neural control | 627 | 145 | 176 | 81.2% | 78.1% | 79.6% | 92.3% |
| V9 neural | 648 | 135 | 155 | 82.8% | 80.7% | 81.7% | 93.2% |
| V9 hybrid | 665 | 143 | 138 | 82.3% | 82.8% | 82.6% | 93.4% |
| V10 neural control | 651 | 176 | 152 | 78.7% | 81.1% | 79.9% | 92.5% |
| V10 neural | 643 | 173 | 160 | 78.8% | 80.1% | 79.4% | 92.3% |
| V10 hybrid | 656 | 140 | 147 | 82.4% | 81.7% | 82.1% | 93.3% |
| V11 joint control | 661 | 159 | 142 | 80.6% | 82.3% | 81.5% | 92.9% |
| V11 joint | 657 | 142 | 146 | 82.2% | 81.8% | 82.0% | 93.2% |
| V11 joint + checker | 663 | 153 | 140 | 81.2% | 82.6% | 81.9% | 93.0% |
| V11 hybrid | 661 | 135 | 142 | 83.0% | 82.3% | 82.7% | 93.4% |
| V12 expanded | 669 | 136 | 134 | 83.1% | 83.3% | 83.2% | 93.7% |
| V12 verifier control | 663 | 132 | 140 | 83.4% | 82.6% | 83.0% | 93.7% |
| V12 verified | 663 | 132 | 140 | 83.4% | 82.6% | 83.0% | 93.7% |
| V12 hybrid | 670 | 119 | 133 | 84.9% | 83.4% | 84.2% | 94.0% |

* V12 made 789 proposals. Of the 119 errors, 59 should have been held and 60 had the right money but the wrong item string. Another 73 eligible purchases received no proposal. The 2,355 correct holds explain why accuracy is higher than recall.
* Compared with V11, V12 recovered 14 exact purchases and lost five. It corrected ten false activations on ineligible messages without introducing another on that subset. Incorrect item strings on eligible proposals fell from 66 to 60. Compared with V9, V12 got five more purchases right with 24 fewer incorrect proposals.
* On the unchanged V11 test of 3,182 messages, V12 scored 84.6% F1 against V9's 83.1% and V11's 83.0%. V12 scored higher than V11 on eight of eleven individual test groups. Results on public9, public11 and public12 went down.

## Which changes helped

The expanded variant uses V11's original verifier and settings with the new candidates. The verifier control and verified variants share a 0.13 cutoff and a 90% neural, 10% verifier mix, excluding prior proposal votes. The control omits new public training data. Their pooled counts are identical. The primary V12 hybrid also changes the weights and cutoff, so the following one-at-a-time comparisons are more informative.

| Same hybrid decision thresholds | Exact | False | Missed | Precision | Recall | F1 | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Restrict selection to V11 choices | 662 | 119 | 141 | 84.8% | 82.4% | 83.6% | 93.8% |
| Remove new verifier | 669 | 123 | 134 | 84.5% | 83.3% | 83.9% | 93.9% |
| Train verifier without new public data | 671 | 118 | 132 | 85.0% | 83.6% | 84.3% | 94.1% |
| Frozen V12 hybrid | 670 | 119 | 133 | 84.9% | 83.4% | 84.2% | 94.0% |

* **More choices helped recall most.** Restricting the final selection to the original number check and five candidates costs eight correct answers. This comparison preserves the scores computed with the full shortlist, including the normalization over choices.
* **The new verifier helped modestly.** Switching it on at the same threshold recovered one net correct proposal and removed four net errors. Switching it off transfers its weight to the remaining evidence. The effects in this table can overlap.
* **The new training passages showed no measurable benefit.** The full hybrid had one fewer correct and one more incorrect proposal than the version fitted without them. The fresh test counts were unchanged. The data were more relevant by selection criteria, but their training contribution was small. We keep the preselected model as primary to avoid picking a winner on the test set.

## Why the 98–99% target is still out of reach

Count each eligible purchase at its first failed stage. If an incorrect candidate wins and also falls below threshold, this table counts the ranking error. The final output would be a hold.

| Model | Unsafe number | Absent from shortlist | Event missed | Outranked | Below cutoff | Correct |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| V12 expanded | 5 | 4 | 32 | 77 | 16 | 669 |
| V12 verifier control | 5 | 4 | 32 | 76 | 23 | 663 |
| V12 verified | 5 | 4 | 32 | 76 | 23 | 663 |
| V12 hybrid | 5 | 4 | 32 | 71 | 21 | 670 |

On the original 789 eligible purchases, the correct pair appeared in the candidate list for **780 (98.9%)**, up from **764 (96.8%)** in V11. On all 803, V12 found it for 794 (98.9%). The 99.5% candidate goal requires 799. The correct pair was available for all 14 eligible new public examples.

* A perfect ranker with the current number check, candidates and expense detector can recover at most **762/803 (94.9%)**. The expense detector alone discards 32 otherwise recoverable purchases.
* Leaving the current ranking in place and removing only the last threshold caps recall at **691/803 (86.1%)**, even before considering the new false proposals.
* To reach 98% recall would require 787 exact purchases, 117 more than V12. At that count, 98% precision would allow at most 16 incorrect proposals. The corresponding 99% point requires 795 exact purchases with at most eight incorrect. The current 98.9% candidate ceiling rules out 99% recall even with perfect detection and ranking.

### Exact proposal F1 by dataset

V9 onward use the hybrid variants. The final three rows overlap. The public total includes the archive.

| Test | Messages | Eligible | V7 | V8 | V9 | V10 | V11 hybrid | V12 hybrid |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| archive | 127 | 36 | 52.5% | 58.5% | 71.4% | 71.4% | 70.6% | 76.5% |
| blind10 | 411 | 130 | 80.6% | 91.0% | 84.6% | 84.2% | 83.1% | 83.4% |
| blind6 | 437 | 104 | 77.6% | 77.5% | 79.4% | 76.5% | 81.0% | 82.9% |
| blind6b | 381 | 112 | 80.2% | 82.9% | 84.8% | 80.7% | 82.4% | 85.2% |
| blind7 | 387 | 109 | 82.0% | 85.0% | 89.8% | 89.3% | 86.1% | 88.0% |
| blind8 | 420 | 116 | 89.9% | 92.5% | 93.3% | 93.2% | 92.4% | 93.2% |
| blind9 | 427 | 128 | 82.9% | 86.9% | 89.6% | 89.6% | 92.2% | 93.4% |
| public10 | 207 | 12 | 0.0% | 21.4% | 30.8% | 25.0% | 18.2% | 27.3% |
| public11 | 146 | 12 | 13.8% | 12.1% | 26.7% | 44.4% | 32.0% | 27.3% |
| public12 | 35 | 14 | 30.8% | 53.3% | 55.2% | 60.0% | 66.7% | 62.1% |
| public9 | 239 | 30 | 36.1% | 37.1% | 53.3% | 56.1% | 60.7% | 58.2% |
| allLayered11 | 3182 | 789 | 76.9% | 80.4% | 83.1% | 82.5% | 83.0% | 84.6% |
| allLayered12 | 3217 | 803 | 76.2% | 79.9% | 82.6% | 82.1% | 82.7% | 84.2% |
| allPublic12 | 754 | 104 | 33.0% | 39.8% | 53.0% | 56.7% | 56.7% | 58.2% |

## Public writing and uncertainty

On the 754 public test messages, V12 made 57 correct and 35 incorrect proposals. V11 made 57 correct and 40 incorrect. V12 recovered three exact purchases and lost three. Its public precision was 62.0% and recall was 54.8%. It found the right candidate for 100 of 104 eligible purchases, then lost seven at expense detection, 26 at ranking and ten at the final cutoff. This is the main reason to avoid inferring user experience from the pooled score.

### New test only

| Model | Correct | False | Missed | Precision | Recall | F1 | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V9 hybrid | 8 | 7 | 6 | 53.3% | 57.1% | 55.2% | 74.3% |
| V10 hybrid | 9 | 7 | 5 | 56.2% | 64.3% | 60.0% | 77.1% |
| V11 hybrid | 10 | 6 | 4 | 62.5% | 71.4% | 66.7% | 77.1% |
| V12 expanded | 10 | 6 | 4 | 62.5% | 71.4% | 66.7% | 77.1% |
| V12 verifier control | 9 | 6 | 5 | 60.0% | 64.3% | 62.1% | 74.3% |
| V12 verified | 9 | 6 | 5 | 60.0% | 64.3% | 62.1% | 74.3% |
| V12 hybrid | 9 | 6 | 5 | 60.0% | 64.3% | 62.1% | 74.3% |

Only one previously correct purchase changed, V12P0075. V12 held it even though the extracted fields were correct. Four other messages on which a proposal was inappropriate still received one. Two more had the wrong item. In V12P0050 the model picked a platform instead of the product. In V12D0024 it omitted the product's used condition. See [examples](../Intelligence/V12/public.csv) with [source credits](../Intelligence/V12/credits.csv).

The fresh set has just 14 eligible purchases from 35 passages and 34 contributor groups. A single purchase changes recall by 7.1 percentage points. Across 4,000 paired resamples of contributor groups, the central 95% range for V12 minus V11 F1 was −16.1 to 0.0 points. Relative to V9 it was −17.2 to +30.6 points. These ranges describe sensitivity to this sample. They cannot correct topic bias or uncertain references.

### How much depends on the labels

* **Eligibility and extraction.** A second AI reader saw only the 35 new messages and their IDs. It selected nine purchases. The same single-number rule excluded one containing a price plus two resolution dimensions. Of eight remaining, all eight were also eligible under the original labels but only six matched exactly. V12 F1 was 43.5% under this alternative reading and 57.1% on the 27 messages where both labels agreed completely, versus the primary 62.1% on all 35.
* **Item meaning.** Two other blinded AI readers independently judged all 60 pooled V12 item mismatches, with reference and model sides shuffled. Both called nine equivalent, 38 different and six uncertain. They disagreed on seven. Allowing only the nine unanimous equivalents changes V12 precision to 86.1%, recall to 84.6% and F1 to 85.3%. This is a V12-only sensitivity check. Keep strict results for all cross-version comparisons. None of these labels are human adjudications.

## What changed

The [plan](../Intelligence/V12/Protocol.md) and [frozen settings](../Intelligence/V12/recipe.json) separate finding plausible answers from choosing the right one. The existing iPhone conversation, ledger, language support and confirmation rules remain unchanged.

1. **Generate alternatives.** The [generator](../Intelligence/v12_candidates.py) keeps the original five item and price pairs when present and offers up to 32. It includes variants with balanced closing brackets and allows a spaced dash between a word and a price. Every amount must be copied from this message and stay outside the item span. Multiple numeric tokens, attached negative signs, percent suffixes and malformed digit groups remain ineligible. Commas and periods stay as written. A spaced hyphen can still mean a negative sign, as in “I paid - 15 for gas”. This ambiguity needs review before any production use.
2. **Collect actual mistakes.** Split 25,102 prior training messages into [five groups](../Intelligence/V12/folds.json) keeping known contributors, related examples and normalized duplicates together. Fit two V11 neural networks per split, including their vocabularies, on the other four groups. Score every held-out group with its two networks. Use the neural V11 decision rule on those predictions. The earlier hybrid's votes and checker would have seen training messages and stay out of these features.
3. **Fit two verification models.** Among 12,656 usable predictions there were 8,537 correct holds, 2,755 exact proposals, **869 false activations, 225 wrong items and 270 missed purchases**. The [trainer](../Intelligence/v12_verify.py) gives actual false activations and misses 1.5 times the weight in the eligibility classifier. Wrong selections get the same multiplier in the item ranker. The ranker distributes probability across the competing items, conditional on eligibility. Alternatives without a unique eligible reference are excluded from positive training. See the [counts and mistake IDs](../Intelligence/V12/training.json).
4. **Add new sources.** The frozen V11 networks scored 73 new training passages without fitting on them. Of these, 55 had usable supervision, including 27 eligible purchases. Their baseline predictions included one false activation, six wrong names and eleven misses. These examples receive double weight. The final eligibility classifier learned from 12,711 decisions. The ranker learned from 3,269 cases with multiple candidates.
5. **Choose on development.** Optimize the shortfall from 98% across four equally weighted development groups, pooling the public development sets. Keep V11 hybrid intent scores, expense detection, review fields and numerical role predictions fixed. All four variants use the same 0.62 expense threshold. V12 hybrid combines 63% neural joint score, 27% prior support from V9 and V10 and 10% new verifier score. The 0.19 cutoff is a decision score with no calibrated probability interpretation. We froze the [sweep](../Intelligence/Results/v12_validation.json), models and scoring at commit 449f59b before running the new test.

## Where the new examples came from

We collected 78 licensed [Arqade passages](../Intelligence/V12/Sources.md) and 54 [personal project documentation excerpts](../Intelligence/V12/Writing.md). All predate November 2022. The writing and dates support likely human authorship. The authors, transactions and prices are unverified. Preserve the [source credits](../Intelligence/V12/credits.csv), project notices and source-specific licenses with the examples and annotations.

| Partition | Profiles or owners | Messages | Expense events | Explicit personal amounts | Eligible |
| --- | ---: | ---: | ---: | ---: | ---: |
| Train | 72 | 73 | 53 | 39 | 29 |
| Development | 23 | 24 | 18 | 13 | 9 |
| Test | 34 | 35 | 25 | 19 | 14 |
| Total | 129 | 132 | 96 | 71 | 52 |

Targeting first-person price language raised the eligible fraction of new training examples to 29/73 (39.7%) from V11's 33/454 (7.3%). We checked previous text and price variants, contributor groups within each source and prior project owners. A site profile or project owner is an imperfect proxy for authorship. Aliases and cross-site overlaps can persist. Excerpts can lose surrounding context. Hobby projects and gaming are heavily overrepresented. The sample cannot establish everyday usage rates. All new annotations are provisional AI judgments.

## Expense detection, fields and safety

Expense detection is broader than safe entry. V12 recognized 1,630 of 1,712 expense events, with 76 false detections. That gives 95.5% precision and 95.2% recall. Deciding whether a proposal is appropriate, ignoring its contents, gave 92.5% precision and 90.9% recall. That easier task hides 60 wrong item strings.

| Model | Item F1 | Paid F1 | Bill F1 | Full record F1 | Role accuracy |
| --- | ---: | ---: | ---: | ---: | ---: |
| V9 hybrid | 81.0% | 90.8% | 73.0% | 75.4% | 91.9% |
| V10 hybrid | 82.0% | 92.1% | 70.0% | 76.9% | 93.1% |
| V11 hybrid | 82.5% | 92.5% | 76.9% | 77.9% | 93.5% |
| V12 expanded | 82.5% | 92.5% | 76.9% | 77.9% | 93.5% |
| V12 verifier control | 82.3% | 92.7% | 76.9% | 77.9% | 93.6% |
| V12 verified | 82.3% | 92.7% | 76.9% | 77.9% | 93.6% |
| V12 hybrid | 82.8% | 92.7% | 76.9% | 78.4% | 93.6% |

Full record F1 scores all expense events including ones requiring review. Role accuracy here compares personal payment, shared total and other on annotated numeric positions. On separate eight-way tests the unchanged raw V11 role model scored 78.4% on 421 blind10 numbers and 63.6% on 264 public10 numbers.

* **Incorrect proposals can still change a balance.** Of 59 incorrect activations, four involved someone else paying. Across all proposals 37 assigned a personal payment where none was annotated, down from 41 for V11. Two used a shared total as the personal amount. These categories can overlap. Copying digits from the current message prevents importing a prior price but does not establish who paid or why.
* **Review fields need scrutiny too.** Across both proposals and review suggestions, 92 personal amounts lacked a reference personal payment. Eight of 82 shared bills supplied the personal amount in the output. Nine of 49 cases with an unknown share were given a personal amount.
* **Historical app fixtures.** On the 144-message offline Swift fixture replay, the fields matched jointly for 50 of 51 priced single purchases. Nine of 75 expected holds and three of 16 multi-line cases were marked ready. On the older 1,027-message public price benchmark, 197 of 208 single numeric amounts matched and none of 348 missing-price cases was marked ready. These are offline model checks. The iOS app does not run this model.

## Purchase routing across all versions

All 27 variants were evaluated on 7,058 test messages across 24 datasets. The ten development groups add 2,559 messages and are excluded from the scores below. This table measures the binary purchase decision at each model's own cutoff. Versions before V7 cannot emit native item spans. The controlled results in the full report also give each classifier the same V12 hybrid extraction and replace the expense detector with its purchase decision. V6B shares V6 routing. The four V12 variants retain V11 hybrid routing by design. V10 hybrid remains slightly ahead on binary routing F1.

| Model | Correct | False | Missed | Precision | Recall | F1 | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V1 | 1599 | 198 | 1484 | 89.0% | 51.9% | 65.5% | 76.2% |
| V2 | 2217 | 264 | 866 | 89.4% | 71.9% | 79.7% | 84.0% |
| V3 public | 2235 | 275 | 848 | 89.0% | 72.5% | 79.9% | 84.1% |
| V3 combined | 2391 | 277 | 692 | 89.6% | 77.6% | 83.2% | 86.3% |
| V4 | 2445 | 257 | 638 | 90.5% | 79.3% | 84.5% | 87.3% |
| V4B | 2499 | 235 | 584 | 91.4% | 81.1% | 85.9% | 88.4% |
| Independent | 2518 | 302 | 565 | 89.3% | 81.7% | 85.3% | 87.7% |
| Independent retrained | 2385 | 174 | 698 | 93.2% | 77.4% | 84.5% | 87.6% |
| V5 | 2481 | 178 | 602 | 93.3% | 80.5% | 86.4% | 88.9% |
| V6 | 2645 | 205 | 438 | 92.8% | 85.8% | 89.2% | 90.9% |
| V6B | 2645 | 205 | 438 | 92.8% | 85.8% | 89.2% | 90.9% |
| V7 | 2682 | 228 | 401 | 92.2% | 87.0% | 89.5% | 91.1% |
| V8 | 2732 | 248 | 351 | 91.7% | 88.6% | 90.1% | 91.5% |
| V9 neural control | 2602 | 161 | 481 | 94.2% | 84.4% | 89.0% | 90.9% |
| V9 neural | 2691 | 136 | 392 | 95.2% | 87.3% | 91.1% | 92.5% |
| V9 hybrid | 2830 | 211 | 253 | 93.1% | 91.8% | 92.4% | 93.4% |
| V10 neural control | 2881 | 302 | 202 | 90.5% | 93.4% | 92.0% | 92.9% |
| V10 neural | 2868 | 276 | 215 | 91.2% | 93.0% | 92.1% | 93.0% |
| V10 hybrid | 2874 | 202 | 209 | 93.4% | 93.2% | 93.3% | 94.2% |
| V11 joint control | 2860 | 273 | 223 | 91.3% | 92.8% | 92.0% | 93.0% |
| V11 joint | 2839 | 239 | 244 | 92.2% | 92.1% | 92.2% | 93.2% |
| V11 joint + checker | 2839 | 239 | 244 | 92.2% | 92.1% | 92.2% | 93.2% |
| V11 hybrid | 2865 | 197 | 218 | 93.6% | 92.9% | 93.2% | 94.1% |
| V12 expanded | 2865 | 197 | 218 | 93.6% | 92.9% | 93.2% | 94.1% |
| V12 verifier control | 2865 | 197 | 218 | 93.6% | 92.9% | 93.2% | 94.1% |
| V12 verified | 2865 | 197 | 218 | 93.6% | 92.9% | 93.2% | 94.1% |
| V12 hybrid | 2865 | 197 | 218 | 93.6% | 92.9% | 93.2% | 94.1% |

The [full results](../Intelligence/Results/v12_evaluation.json) include groups, overlapping aggregates, subsets, per-model thresholds, historical price tests, supported ten-class scores and annotated-only field tests. A missing label cannot supply a negative case. The historical ten-class macro F1 includes zero for an absent class, so use care with subsets missing entire classes. The binary numbers above do not use that convention.

## Verification and next experiment

All 106 research tests passed. A second fit reproduced the ten fold models and scores, both verifiers, the selected settings and the development sweep. A separate checkout replayed the evaluation from frozen baseline vectors and reproduced the JSON and all six CSV exports byte for byte. Offline Chromium matched all 9,617 examples for V9 through V12 hybrid on the top label, decision, event, readiness, reason and extracted offsets. All 810 numerical role labels also matched for each of V10, V11 and V12. The dashboard check covered 728 views and 40,788 metric cells. No iPhone, Apple Intelligence or on-device latency evaluation was performed.

For V13, prioritize **jointly ranking a complete purchase against an explicit hold option**, using the expense probability as evidence. This gives the ranker a chance to recover purchases that the current detector excludes. Keep personal payment evidence mandatory. Train on cross-fitted confusions between the product, merchant and modifiers, including matched examples of estimates, someone else's payment and unknown shares. Compare against a frozen V12 on a fresh set of short conversational English expenses with independently adjudicated item and payer labels. Track wrong-payer, wrong-amount and unwanted proposal counts alongside exact precision and recall. A run with more public hobby excerpts alone would give little evidence about those errors.

The [future participant design](Plan.md#later-exploration--who-paid-and-whose-expense-it-was) keeps who paid, who incurred the expense and who repaid whom separate. No participant data is stored by V12.
