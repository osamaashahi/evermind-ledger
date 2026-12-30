# Evermind V7 transaction extraction

**Keep V7 in research.** On 387 new blind English messages, V7 made 108 proposals for verification. **89 were entirely correct**. That is 82.4% precision and 81.7% recall. The target of 98–99% across metrics remains unmet. No app behavior or ledger entries changed.

[Reproduce the analysis and offline tester](../Intelligence/V7/README.md) · [Evaluation](../Intelligence/Results/v7_evaluation.json) · [Error breakdown](../Intelligence/Results/v7_diagnostics.json) · [Protocol](#protocol-before-fitting) · [Model freeze](https://github.com/osamaashahi/evermind-ledger/commit/00ec3a0)

## What happened on new messages

The blind sample contains 196 reported personal expenses and 191 non-expenses. Only 109 reports have enough information for the single-payment verification path. The original classification task calls 173 messages purchases. An incomplete payment can be a real expense while requiring clarification. The different denominators reflect those separate questions.

| V7 task | Correct positive | False | Missed | Precision | Recall | Accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Original purchase route | 151 | 12 | 22 | 92.6% | 87.3% | 91.2% |
| Recognize a personal expense | 190 | 14 | 6 | 93.1% | 96.9% | 94.8% |
| Decide if eligible | 97 | 11 | 12 | 89.8% | 89.0% | 94.1% |
| Exact item | 171 | 27 | 19 | 86.4% | 90.0% | 91.0% |
| Exact personal amount | 139 | 13 | 17 | 91.4% | 89.1% | 92.5% |
| Exact group bill | 15 | 1 | 0 | 93.8% | 100.0% | 99.7% |
| Expense with all fields correct | 161 | 43 | 35 | 78.9% | 82.1% | 87.3% |
| Expense with all fields and reason correct | 155 | 49 | 41 | 76.0% | 79.1% | 85.8% |
| **Exact proposal for verification** | **89** | **19** | **20** | **82.4%** | **81.7%** | **92.0%** |

Figures are end to end. A wrong field counts as a false output and a missed correct answer. Accuracy includes correct empty answers and correct holds. The 267 correct holds raise proposal accuracy. The exact proposal F1 is 82.0%. Approximate Wilson 95% intervals are 74.2–88.4% for proposal precision and 73.4–87.8% for recall. Related synthetic messages can violate the independence assumption. These intervals cannot establish real-world performance.

The seven expense reasons plus no expense were correct on 349/387. An estimate or unit rate should prompt a question about the exact total. For a shared bill, the tester can show the user's payment and group total separately. The question text is a fixed rendering of the predicted reason. Its conversational quality was not scored.

### Which mistakes matter

- **Eleven proposals should have been held.** Six were non-expenses, including two corrections, two other payers, a refund and a plan. Three were approximate prices. One lacked an item. One combined a deletion with a purchase. For example, V7 proposed entering “Budget $150 for the reunion dinner.”
- **Eight eligible proposals named the wrong item.** All eight had the right amount. “I used cash at H Mart, 2.49 on tofu.” produced the merchant instead of tofu. “cofee 4.95 on amex” produced the payment method. Exact matching also penalizes shorter labels such as “flight” for “flight to Denver.” These errors differ in practical severity, and all count.
- **Twelve eligible purchases were held.** Four failed expense recognition. The rest failed downstream, including three presented as shared bills. The eight wrong proposals bring total missed correct proposals to 20.
- **Shared payments remain risky.** All 15 stated group totals were recovered. None of the eight with a bill and no explicit personal amount leaked into the personal field. Across all 23 sharing messages, four of 13 stated personal payments were missed. The historical annotations contain seven cases where a bill became a personal payment, out of only 15 stated bills. The fresh sample alone gives an optimistic impression.

At 98% precision and recall the 109 eligible purchases require at least 107 correct proposals and allow at most two bad proposals at that count. The current shortfall is 18 correct proposals and 17 excess errors. At 99% the corresponding counts are 108 and one.

## Comparison with previous models

Each version keeps its own original intent threshold. The V7 development sweep selected the V6 intent scores with a threshold of 0.49 instead of 0.55. This recovered five new purchases and admitted one additional false referral. Ten-way accuracy remained 336/387 (86.8%) and macro F1 remained 85.9%. V7 uses newly learned models for expense evidence, reasons and source spans. V6B only changed verification eligibility.

| Frozen route | New precision | New recall | New accuracy | Prior precision | Prior recall | Prior accuracy |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| V1 | 90.8% | 45.7% | 73.6% | 88.4% | 56.3% | 79.8% |
| V2 | 88.4% | 70.5% | 82.7% | 89.3% | 78.6% | 87.8% |
| V3 public | 88.6% | 71.7% | 83.2% | 89.3% | 78.7% | 87.8% |
| V3 combined | 90.3% | 75.7% | 85.5% | 89.6% | 84.4% | 89.9% |
| V4 | 90.3% | 75.7% | 85.5% | 90.8% | 85.5% | 90.8% |
| V4B | 91.4% | 80.3% | 87.9% | 92.0% | 86.6% | 91.7% |
| Independent | 91.5% | 75.1% | 85.8% | 88.9% | 88.8% | 91.2% |
| V5 retrain | 94.7% | 72.8% | 86.0% | 93.4% | 84.0% | 91.3% |
| V5 | 92.7% | 80.3% | 88.4% | 93.9% | 86.9% | 92.6% |
| V6 | 93.0% | 84.4% | 90.2% | 93.8% | 92.2% | 94.5% |
| V6B | 93.0% | 84.4% | 90.2% | 93.8% | 92.2% | 94.5% |
| V7 | 92.6% | 87.3% | 91.2% | 93.1% | 93.1% | 94.5% |

The earlier aggregate covers 4,659 unique test messages. V7 recovered 17 more purchases than V6 while adding 15 false referrals. Accuracy barely moved. Development examples and overlapping diagnostic subsets are excluded from this aggregate. The full export compares 12 variants on 32 views, including all 16 disjoint test groups, six subgroups, five aggregates and five development sets. There are 5,046 unique test messages and 1,779 development messages. All previously published comparable intent, expense and eligibility figures were checked during replay.

### Tasks introduced with V6

| Model | Personal expense precision / recall | Eligibility precision / recall | False eligibility | Missed eligibility |
| --- | ---: | ---: | ---: | ---: |
| V6 | 95.8% / 93.9% | 84.5% / 85.3% | 17 | 16 |
| V6B | 95.8% / 93.9% | 85.7% / 88.1% | 16 | 13 |
| V7 | 93.1% / 96.9% | 89.8% / 89.0% | 11 | 12 |

Expense recognition on the new sample gained six true positives and six false positives relative to V6. Eligibility improved in both directions, but eight wrong item names remained among correctly selected messages. On the earlier 437 and 381 cases combined, V7 reduced false eligibility from 34 to 14 and captured 198 eligible messages against V6's 199. Two independent ratings on 1,277 earlier messages also remain in the report.

Earlier intent classifiers cannot extract amounts or items. A separate controlled comparison uses the same V7 extractor and verification scoring with each purchase route. On the new set, the V6 route produced 84 exact proposals and 17 errors. The V7 purchase route produced 87 and 17. V7's actual expense decision produced 89 and 19. Switching upstream routes alone leaves many errors.

## Extraction on earlier evidence

| Sample | What was checked | Exact |
| --- | --- | ---: |
| V6 blind | Complete proposals on 104 eligible messages | 78 of 97 proposed |
| V6B blind | Complete proposals on 112 eligible messages | 91 of 115 proposed |
| Earlier annotated positives | All fields on the correct expense | 1,304/1,808 |
| Public single numeric prices | Same digit string within one annotated price | 183/208 |
| Public prices in any format | Exact literal including units and currency affixes | 130/279 |
| Swift priced single lines | Exact item and amount | 51/51 |
| Swift single lines including incomplete | Exact item and amount or correct absence | 52/53 |
| Swift all purchases | Complete line set | 52/69 |

The public numeric subset excludes 51 written prices, nine multi-price messages and 11 other unsupported formats. Public price annotations lack a payer label and cannot validate personal payment attribution. Of 348 explicitly unpriced examples, two still produced amounts. The original Swift fixture includes 16 multi-line purchases that V7 cannot return. All count as misses and four were incorrectly marked eligible. Ten of 75 Swift holds were marked eligible. The perfect 51-case result covers a narrow task.

## What to change next

After freezing, we checked where the expected item appeared among the extractor's candidates before applying any cutoffs. On the 109 new eligible cases it ranked first 99 times, second six times and third twice. **Even perfect routing would cap recall at 90.8% with the current first choice.** The correct item appears in the first three candidates on 107/109 cases. That is an upper bound if a perfect selector already knew the answer.

Test a joint selector that scores the item, payment and payer together against an explicit hold option. Collect difficult contrasts between a merchant, a payment method, a purchase and surrounding context. Include estimates, plans, corrections, other payers and missing shares. Keep all 387 examples for regression only. Use another unseen English sample with independent human authors and two reviewers before claiming a release-level accuracy. Keep currency validation and ledger writes outside the experiment.

## Protocol before fitting

Target 98% or better for precision, recall and accuracy on each decision, with 99% as a stretch goal. Report numerator and denominator, missed purchases, invented payments, exact span quality and the proportion of fully correct transaction proposals. No scoring credit for a correct intent when an amount or item is wrong. Keep all test and development data out of fitting. Freeze the weights and operating points before scoring test messages. No changes to the app or ledger. English, local CPU, no external packages, product lists or regional money rules.

Use a learned extractor that can copy an item, the amount paid by the speaker, and a separate group bill from the input. Preserve source evidence as half-open character offsets. Do not convert into minor units, invent an amount, infer an unstated equal split, or copy a previous message. Distinguish an approximate price, unit rate, missing detail, shared expense, mixed message and non-expense. Eligibility means a single identified expense with one exact numeric total for verification. Uncertainty should lead to a question or review. Multiple payments are outside the single-proposal path. Measure that limitation explicitly on the existing ledger fixtures.

Train from existing training partitions and new labeled English examples. Hold out separately authored development and blind messages with exact fields. Verify ID, canonical, token and number-masked disjointness against all earlier inputs. Writers are AI systems in separate tasks from the same model family. Re-annotation of older messages is evaluation only. Use numeric amount strings for exact-copy tests and report coverage of older written prices separately.

Use only development labels to choose settings. Optimize the largest deficit to 98% across the relevant precision, recall and accuracy measures, then total deficit, then prefer recall. Compare frozen V1 through V6 and the V6B readiness change across all old evaluation groups, overlapping subsets and development samples. Keep V6 as the intent and recognition reference. Test a learned refinement where supported. Separate classifiers that cannot emit spans from span-capable systems. A shared V7 extractor behind an earlier routing decision is a controlled comparison, never a claim about native extraction. Compare with existing public price annotations and the original 144 ledger examples. Retain all failures. Only the new blind set is fresh for V7.
