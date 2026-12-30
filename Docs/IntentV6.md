# Evermind Intelligence V6

**V6 improves recall, but verification eligibility remains too unreliable for automatic entry.** On the two new synthetic samples combined, V6 recognized 357 of 373 reported expenses. On the original purchase routing task, V6 caught 19 more purchases than V5 with two additional false referrals overall. None of the evaluated models met the full 98–99% goal. The app and ledger remain unchanged.

[Training, replay and offline labs](../Intelligence/V6/README.md) · [Main results](../Intelligence/Results/v6_evaluation.json) · [Follow-up results](../Intelligence/Results/v6b_evaluation.json) · [Evaluation plan](#protocol-before-training) · [V6 freeze](https://github.com/osamaashahi/evermind-ledger/commit/05ef733) · [V6B freeze](https://github.com/osamaashahi/evermind-ledger/commit/624a2cc)

## Two new tests, three decisions

V6 was frozen before either test. The first test contains 437 examples. Its errors informed the **V6B** training study. The second contains 381 examples and was reserved before fitting the follow-up. Both writers were AI systems from the same family working in separate tasks. The combined figures describe the classifiers frozen before the first test. V6B is assessed separately. They cannot establish results for real people or represent the mix of messages an app will receive.

| Decision and dataset | Found | False | Missed | Precision | Recall | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Original purchase routing · 437 | 161 | 12 | 13 | 93.1% | 92.5% | 94.3% |
| Original purchase routing · 381 | 144 | 8 | 23 | 94.7% | 86.2% | 91.9% |
| Original purchase routing · 818 | 305 | 20 | 36 | 93.8% | 89.4% | 93.2% |
| Expense recognition · 437 | 186 | 9 | 6 | 95.4% | 96.9% | 96.6% |
| Expense recognition · 381 | 171 | 9 | 10 | 95.0% | 94.5% | 95.0% |
| Expense recognition · 818 | 357 | 18 | 16 | 95.2% | 95.7% | 95.8% |
| Verification eligibility · 437 | 96 | 16 | 8 | 85.7% | 92.3% | 94.5% |
| Verification eligibility · 381 | 103 | 18 | 9 | 85.1% | 92.0% | 92.9% |
| Verification eligibility · 818 | 199 | 34 | 17 | 85.4% | 92.1% | 93.8% |

- **Original purchase routing** keeps the previous ten intent labels. A referral requires purchase to rank first and clear 0.55. The writers labeled 341 messages as purchases for this task. The ten-way top-label score, before abstention, rose from 707/818 (86.4%) with V5 to 735/818 (89.9%) with V6.
- **Expense recognition** includes 32 additional payments whose original label calls for clarification. For example, “Spent 27” can describe a real payment while omitting the item. V6 identified that a payment occurred, then mistakenly marked the information sufficient for verification. Improving this metric alone cannot establish that entering an expense is safe.
- **Verification eligibility** requires a positive expense decision, a single numeric span that clears basic shape checks and enough item and payment evidence. There are 216 eligible cases. Of the 17 missed candidates, six were lost at expense recognition. False eligibility indicates potential wasted review or a risk to a downstream extractor. No money was recorded and exact ledger amounts were not evaluated.
- **Distance to target.** For expense recognition, 98% recall needs 366 of 373, nine more than observed. At that count 98% precision permits seven false positives, compared with 18. For eligibility, the same goals require at least 212 of 216 and at most four false positives at that count, compared with 199 and 34.

## Original task across versions

Each model keeps its own frozen operating point. Accuracy below is binary routing accuracy. It counts a held nonpurchase as correct and every missed purchase as incorrect. Precision divides correct referrals by all referrals. The original independent fit and V5 retrain share an architecture. The V5 retrain uses 12,332 messages.

### New messages across both tests

| Decision and dataset | Found | False | Missed | Precision | Recall | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| V1 | 153 | 32 | 188 | 82.7% | 44.9% | 73.1% |
| V2 | 252 | 41 | 89 | 86.0% | 73.9% | 84.1% |
| V3 public | 250 | 40 | 91 | 86.2% | 73.3% | 84.0% |
| V3 combined | 272 | 30 | 69 | 90.1% | 79.8% | 87.9% |
| V4 | 273 | 27 | 68 | 91.0% | 80.1% | 88.4% |
| V4B | 279 | 25 | 62 | 91.8% | 81.8% | 89.4% |
| Independent | 281 | 35 | 60 | 88.9% | 82.4% | 88.4% |
| V5 retrain | 268 | 21 | 73 | 92.7% | 78.6% | 88.5% |
| V5 | 286 | 18 | 55 | 94.1% | 83.9% | 91.1% |
| V6 | 305 | 20 | 36 | 93.8% | 89.4% | 93.2% |

On the first test V6 recovered 13 V5 misses without losing a single V5 purchase. It prevented two false referrals and introduced three. On the second it caught six additional purchases with one more false referral in total. Original intent accuracy across ten labels was 91.8% and 87.7% respectively. Both sets were unseen when V6 was selected.

### All 3,841 earlier messages

| Decision and dataset | Found | False | Missed | Precision | Recall | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| V1 | 886 | 104 | 618 | 89.5% | 58.9% | 81.2% |
| V2 | 1198 | 132 | 306 | 90.1% | 79.7% | 88.6% |
| V3 public | 1202 | 134 | 302 | 90.0% | 79.9% | 88.6% |
| V3 combined | 1285 | 151 | 219 | 89.5% | 85.4% | 90.4% |
| V4 | 1305 | 133 | 199 | 90.8% | 86.8% | 91.4% |
| V4B | 1318 | 114 | 186 | 92.0% | 87.6% | 92.2% |
| Independent | 1358 | 169 | 146 | 88.9% | 90.3% | 91.8% |
| V5 retrain | 1281 | 89 | 223 | 93.5% | 85.2% | 91.9% |
| V5 | 1317 | 86 | 187 | 93.9% | 87.6% | 92.9% |
| V6 | 1396 | 92 | 108 | 93.8% | 92.8% | 94.8% |

V6 recovered 91 of V5’s misses but lost 12 earlier successes. It prevented 12 false referrals and introduced 18 (exact two-sided paired p = 0.362 on the negatives). The earlier data informed the choice of architecture. The tests overlap by style and source, so the paired test is descriptive. Across these groups 55 of V6’s 108 missed purchases ranked clarification first. Only 22 ranked purchase first and failed the cutoff. Changing the cutoff alone would cap recall at 94.3% here.

## Model choice and the follow-up

The [selection](../Intelligence/Results/v6_validation.json) used only development rates. The chosen log blend gives 50% weight to the new multi-view classifier and 25% each to V6’s lexical and multi-task classifiers. Both previous fits received zero weight. For recognition the combined score is 25% of the trained event score plus 75% of the sum of purchase and half the clarification score. The event cutoff is 0.53. When the event and number checks pass, eligibility averages the learned readiness score and the purchase score with a cutoff of 0.52. These scores are uncalibrated.

At the same 0.55 purchase cutoff on the first test, the lexical fit found 160 with 11 false referrals, the multi-view fit 144 with 13, and the multi-task fit 162 with 17. The blend found 161 with 12. Across the prior 3,841 cases the lexical fit found six more than the blend but made 44 additional false referrals. All component comparisons are available under `components` in the main JSON.

**V6B tested an extra eligibility classifier.** The original V6 decision won on development, so V6B remains an experimental comparison. Neither intent nor expense recognition changed.

| Decision and dataset | Found | False | Missed | Precision | Recall | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Development · V6 | 87 | 5 | 6 | 94.6% | 93.5% | 96.8% |
| Development · V6B | 88 | 6 | 5 | 93.6% | 94.6% | 96.8% |
| First test, already known · V6 | 96 | 16 | 8 | 85.7% | 92.3% | 94.5% |
| First test, already known · V6B | 98 | 18 | 6 | 84.5% | 94.2% | 94.5% |
| New follow-up test · V6 | 103 | 18 | 9 | 85.1% | 92.0% | 92.9% |
| New follow-up test · V6B | 104 | 18 | 8 | 85.2% | 92.9% | 93.2% |

On the only fresh test for V6B, the extra classifier recovered one eligible expense, prevented one false positive and introduced one. This does not show a reliable improvement in precision.

## Independent ratings of the earlier messages

The two additional AI reviewers agreed on the expense label for 1,274 of 1,277 messages and on eligibility for all 1,277. These are correlated judgments from the same model family. They do not replace human labeling. Both reviews include every disagreement.

| Decision and dataset | Found | False | Missed | Precision | Recall | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Reviewer 1 · expense recognition | 570 | 16 | 33 | 97.3% | 94.5% | 96.2% |
| Reviewer 1 · eligibility | 282 | 27 | 34 | 91.3% | 89.2% | 95.2% |
| Reviewer 2 · expense recognition | 568 | 18 | 32 | 96.9% | 94.7% | 96.1% |
| Reviewer 2 · eligibility | 282 | 27 | 34 | 91.3% | 89.2% | 95.2% |

The 144 earlier Mac fixtures expose particular risk. V6 correctly marked 48 of 49 eligible transactions but also marked 14 ineligible messages ready, for just 77.4% precision. The scores measure text decisions, without rerunning Apple Intelligence or exercising the ledger.

## What to fix next

On the first test, V6 marked “spent roughly $90 on camping gear last weekend” as ready even though the amount was approximate. “I paid my part of a $60 tab with friends” left the speaker’s share unspecified. “Fee reversal posted, $35” was a refund. “didn't cook after all, got takeout for $22” was missed at recognition. These errors need different responses.

A single number is insufficient evidence of a payment. The next experiment should point to the exact text supporting the payer, item, final paid amount and any uncertainty. Test whether a targeted question can resolve the missing fact. Measure wrong amounts, duplicate writes and unnecessary questions separately on new human-written English messages and in the protected ledger pipeline. Until then retain review and deterministic verification.

## Per-dataset comparison

Each cell is purchases found / false referrals. A dash means a class is absent. Rows below the two new tests are overlapping diagnostic subsets or development samples, excluded from test totals. Previous source limitations and licenses are in the [V5](IntentV5.md) and [V3](IntentV3.md) reports.

| Set | Purchases / others | V1 | V2 | V3 public | V3 combined | V4 | V4B | Independent | V5 retrain | V5 | V6 |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V2 synthetic | 103 / 212 | 51 / 7 | 84 / 14 | 82 / 14 | 85 / 7 | 87 / 10 | 89 / 9 | 89 / 5 | 86 / 2 | 91 / 4 | 96 / 3 |
| Earlier synthetic | 260 / 760 | 156 / 17 | 220 / 31 | 214 / 31 | 233 / 36 | 233 / 37 | 239 / 36 | 242 / 39 | 232 / 28 | 242 / 33 | 252 / 32 |
| Ledger fixtures | 69 / 75 | 52 / 13 | 57 / 17 | 63 / 22 | 63 / 21 | 64 / 22 | 64 / 20 | 66 / 23 | 64 / 20 | 61 / 17 | 66 / 20 |
| CLINC150 | 0 / 85 | — / 0 | — / 0 | — / 0 | — / 1 | — / 0 | — / 1 | — / 0 | — / 0 | — / 1 | — / 1 |
| Held-out project owners | 147 / 0 | 82 / — | 127 / — | 146 / — | 146 / — | 146 / — | 146 / — | 147 / — | 146 / — | 147 / — | 147 / — |
| Public language | 400 / 400 | 319 / 37 | 336 / 37 | 327 / 38 | 333 / 58 | 353 / 39 | 349 / 25 | 375 / 77 | 358 / 20 | 354 / 15 | 368 / 15 |
| Additional Tatoeba | 35 / 0 | 14 / — | 24 / — | 30 / — | 31 / — | 33 / — | 33 / — | 34 / — | 26 / — | 32 / — | 33 / — |
| Stack Exchange | 38 / 0 | 11 / — | 14 / — | 16 / — | 23 / — | 24 / — | 27 / — | 29 / — | 24 / — | 24 / — | 26 / — |
| Hardware | 7 / 0 | 5 / — | 5 / — | 5 / — | 6 / — | 6 / — | 7 / — | 6 / — | 6 / — | 6 / — | 7 / — |
| NLU++ banking | 0 / 117 | — / 8 | — / 10 | — / 8 | — / 8 | — / 7 | — / 5 | — / 11 | — / 8 | — / 5 | — / 7 |
| V4 blind | 120 / 180 | 54 / 1 | 83 / 4 | 83 / 3 | 94 / 4 | 94 / 4 | 97 / 5 | 101 / 3 | 91 / 2 | 96 / 2 | 106 / 4 |
| V4B blind | 133 / 223 | 50 / 12 | 95 / 12 | 88 / 12 | 110 / 10 | 111 / 8 | 110 / 7 | 108 / 7 | 97 / 5 | 107 / 6 | 118 / 8 |
| V5 blind | 192 / 285 | 92 / 9 | 153 / 7 | 148 / 6 | 161 / 6 | 154 / 6 | 157 / 6 | 161 / 4 | 151 / 4 | 157 / 3 | 177 / 2 |
| V6 blind | 174 / 263 | 74 / 15 | 123 / 22 | 125 / 20 | 136 / 15 | 137 / 12 | 140 / 10 | 145 / 22 | 137 / 13 | 148 / 11 | 161 / 12 |
| V6B blind | 167 / 214 | 79 / 17 | 129 / 19 | 125 / 20 | 136 / 15 | 136 / 15 | 139 / 15 | 136 / 13 | 131 / 8 | 138 / 7 | 144 / 8 |
| Challenge | 24 / 216 | 17 / 3 | 20 / 6 | 20 / 9 | 23 / 9 | 22 / 11 | 22 / 10 | 24 / 11 | 23 / 9 | 23 / 10 | 24 / 10 |
| Mobile | 26 / 234 | 15 / 6 | 22 / 16 | 23 / 15 | 23 / 19 | 22 / 19 | 23 / 17 | 24 / 16 | 24 / 13 | 22 / 16 | 26 / 16 |
| Everyday | 80 / 180 | 54 / 5 | 65 / 2 | 66 / 3 | 71 / 4 | 71 / 3 | 76 / 6 | 73 / 6 | 67 / 5 | 73 / 5 | 78 / 5 |
| Pairs | 130 / 130 | 70 / 3 | 113 / 7 | 105 / 4 | 116 / 4 | 118 / 4 | 118 / 3 | 121 / 6 | 118 / 1 | 124 / 2 | 124 / 1 |
| Language with price | 52 / 0 | 29 / — | 39 / — | 41 / — | 43 / — | 49 / — | 45 / — | 49 / — | 43 / — | 47 / — | 49 / — |
| Language without price | 348 / 0 | 290 / — | 297 / — | 286 / — | 290 / — | 304 / — | 304 / — | 326 / — | 315 / — | 307 / — | 319 / — |
| Dev · original | 85 / 313 | 43 / 3 | 77 / 4 | 72 / 3 | 80 / 4 | 80 / 4 | 75 / 8 | 82 / 3 | 77 / 1 | 80 / 1 | 83 / 3 |
| Dev · V4 | 120 / 208 | 56 / 21 | 93 / 22 | 89 / 21 | 97 / 22 | 103 / 16 | 107 / 15 | 108 / 24 | 105 / 8 | 107 / 8 | 111 / 7 |
| Dev · V5 | 149 / 263 | 59 / 19 | 108 / 26 | 105 / 28 | 124 / 23 | 123 / 19 | 131 / 25 | 121 / 25 | 122 / 19 | 134 / 19 | 140 / 21 |
| Dev · V6 | 141 / 203 | 63 / 10 | 105 / 14 | 104 / 12 | 114 / 12 | 114 / 10 | 117 / 10 | 117 / 11 | 108 / 7 | 114 / 7 | 125 / 5 |

## Protocol before training

Aim for at least 98% precision, recall, binary accuracy and top intent accuracy, with 99% as the stretch goal. Treat each target separately. A purchase sent to review is still missed for the original routing metric. Scores never authorize a ledger entry. Keep this experiment outside the app, in English, with local training and no external packages or currency-specific conditions.

The V5 specialist suppressed valid purchases while blocking errors. V6 will separate three questions about the same message.

1. Did the speaker report an actual personal expense? Count clear shorthand and explicit payments even when the item or amount is missing. Exclude queries, edits, other payers, plans, refunds, quotes and unrelated events. An unresolved report with no evidence of a completed expense is negative.
2. Which of the ten existing intents best describes the request? Keep the historical annotation policy including the clarify class. Score purchase referrals and top labels on the same data as V5.
3. Is there enough evidence to propose a simple expense for verification? Require an identified item or basket and one explicit numeric total. Prices in words, mixed actions, unresolved payers, shared payments, multiple amounts and missing details need review. This is a label for eligibility to verify. Correct span extraction, final accounting and ledger safety are separate tests.

Use only previous training rows and new fictional English training messages for fitting. Use earlier development and separately written development data for model selection. Separate writers prepare a new blind sample before selection. Screen new data for overlap against all earlier splits, including numeric and punctuation variants. Report source limitations. These new messages are written by AI, with no evidence of reliability on people's own messages.

Compare locally trained feature models and blends with prior models. Select on development only. Minimize the largest deficit to 98% among purchase precision, recall, routing accuracy and ten-way accuracy, then prefer the smaller total deficit and higher recall. Balance development sets equally. Independently choose the event and readiness decisions using the new multi-label development set, with the same objective on their respective precision, recall and accuracy. Include missed readiness due to upstream decisions. Keep the original task and new tasks separate. No optimizing against historical tests, their prior decisions or the blind sample.

Freeze the models and cutoffs in Git before scoring the evaluation data. Compare V1 through V6, the original independent model and its V5 retrain at their frozen settings across every previous group, subset and development set. Report historical and new blind performance separately, paired changes against V5 and V4B, and what each part adds. Keep any regressions. The only fresh test is the new blind set. A claim that all targets are met requires all comparable measures to reach the threshold on each mixed benchmark, including the blind set.

### Additional check before opening V6 results

The old benchmark only labels the original task. Give two isolated AI reviewers the shuffled text of the 144 Mac fixtures and three earlier blind samples (1,277 messages). Withhold the source names, original labels, all predictions and new test. Each reviewer independently labels expense occurrence and eligibility for verification. Keep both ratings and report performance against each reviewer, counting every disagreement. Measure agreement as a check on the definitions. Neither review can affect training, model choice or the primary blind test.

## Follow-up protocol after opening V6

The original blind results showed 96 of 104 eligible expenses and 16 false eligibility decisions. Try one separate V6B study of verification eligibility. The 437 examples are now known and cannot be used for model choice. Keep V6, its event and intent decisions, the numerical condition and all previous scores unchanged. Add one conditional model for whether the stated amount and item are sufficient. Train on earlier eligible training inputs and new fictional contrast pairs about uncertainty, shares, referents and multiple actions. Never train on past tests or use their predictions to choose the blend.

Reserve another blind writing task before scoring the follow-up. Reuse the 344 development cases for selection. Require at least 87 eligible transactions recovered, then minimize false eligibility decisions, then maximize recall. Also report a comparison on the new sample at the original V6 settings. Compare the original and revised readiness measures against both earlier reviewers as well. Changes on previously opened examples are diagnostic. Only the new test can measure this follow-up on unseen language. This is the last model selection round in this study.

### Decision before the V6B blind test

The incumbent won on development, finding 87 of 93 eligible expenses with five false positives. **Retain V6.** Report the highest ranked nonzero specialist (25% specialist, 75% V6, cutoff 0.41) separately as the V6B challenger. It recovered one additional eligible expense but introduced one additional false positive on development. Store this rejected candidate for the comparison only. No choice will be made on the new test.
