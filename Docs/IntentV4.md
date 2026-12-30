# Evermind Intelligence V4

**Keep the classifier in research.** V4 reduced false purchase referrals by 12.2% on the fixed benchmark. Its follow-up, V4B, reduced them by 26.7% while finding 34 more purchases than V3 combined. That clears the aggregate target. The benefit is concentrated in one source, and V4B fell below the recall requirement on the original development sample. Neither model controls the iPhone app.

[All five models](../Intelligence/Results/v4b_evaluation.json) · [Original V4 report](../Intelligence/Results/v4_evaluation.json) · [Data and reproduction](../Intelligence/V4/README.md) · [Try a message](#run-locally) · [Protocol](#experiment-design-before-training)

A **referral** means the classifier thinks a message describes a purchase and sends it for verification. A false referral could be a quote, a correction or another person's payment. The classifier receives a single message, has no conversation history, and outputs no item, price or currency. These are intent results. They do not measure incorrect ledger entries.

## Fixed benchmark

All ten previous sets contribute once. Of 2,708 messages, 1,059 are purchases and 1,649 should be held back. A purchase that gets an abstention counts as a miss. Precision is the share of referrals that really are purchases. Recall is the share of purchases referred.

| Model | Purchase cutoff | Purchases found | Recall | False referrals | False rate | Precision | All abstentions |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V2 | 0.65 | 867 | 81.9% | 109 | 6.6% | 88.8% | 270 |
| V3 public | 0.75 | 883 | 83.4% | 113 | 6.9% | 88.7% | 299 |
| V3 combined | 0.75 | 920 | 86.9% | 131 | 7.9% | 87.5% | 317 |
| V4 | 0.70 | 946 | 89.3% | 115 | 7.0% | 89.2% | 228 |
| V4B | 0.70 | 954 | 90.1% | 96 | 5.8% | 90.9% | 219 |

**Where the result comes from.** The 800 public language messages account for 33 of the 35 fewer false referrals for V4B. Outside that set, V3 combined made 73 false referrals, V4 made 76 and V4B made 71. They found 587, 593 and 605 of the other 659 purchases respectively. The language sample includes many unpriced sentences and one account contributed 429 rows. We cannot assume the same improvement in a live diary.

**Which decisions changed.** Relative to V3 combined, V4 fixed 42 false referrals and introduced 26. It recovered 45 purchases and lost 19. V4B fixed 60 and introduced 25, recovered 63 purchases and lost 29. The two-sided exact paired tests on nonpurchases give p = 0.068 for V4 and p = 0.00019 for V4B. These are descriptive comparisons on repeatedly inspected data with related messages. The V4B comparison was designed after seeing the V4 results. Neither p-value establishes real-world significance.

**What the threshold changed.** Holding the cutoff at V3 combined’s 0.75 gives V4 933 purchases and 108 false referrals, and V4B 941 purchases and 89 false referrals. On the second blind set this higher threshold would lose three V4B purchases to prevent two false referrals. These diagnostics did not change the frozen thresholds.

## Two separate blind tests

Both tests were written by AI in separate tasks from the same model family. Neither is a sample of independent human users. V4 was frozen before the first test. Its results were known when designing V4B. Only the second test was unseen for the follow-up. No blind messages were used in training or threshold selection.

Each entry shows **purchases found / false referrals**. Columns for correct intent count the top label before any threshold, across all ten intents.

| Model | First test, 120 purchases + 180 others | Correct intent / 300 | Second test, 133 purchases + 223 others | Correct intent / 356 |
| --- | ---: | ---: | ---: | ---: |
| V2 | 83 / 4 | 251 | 95 / 12 | 293 |
| V3 public | 83 / 3 | 255 | 88 / 12 | 296 |
| V3 combined | 94 / 4 | 262 | 110 / 10 | 314 |
| V4 | 94 / 4 | 263 | 111 / 8 | 314 |
| V4B | 97 / 5 | 260 | 110 / 7 | 315 |

On the first blind test V4 and V3 combined tied on both measures. V4 gained and lost six purchases and exchanged one false referral for another. On the second, V4B prevented three false referrals and introduced none versus V3 combined. It gained and lost five purchases, leaving recall at 82.7% and improving precision from 91.7% to 94.0%. **Three discordant nonpurchases give p = 0.25**, too little evidence for a reliable reduction. Against V4, V4B missed one more purchase while preventing one additional false referral on this set.

### Remaining risks

- **Incomplete information.** On the fixed test V4B referred 34 messages labeled clarify, down from 55 with V3 combined. In the [second blind set](../Intelligence/V4/followup.csv), all five models still referred “i paid 36” (YF0098). A missing item needs a follow-up. A real amount alone cannot establish a payment.
- **Payer confusion.** V4B sent 19 other-payer messages for verification versus 17 with V3 combined and 21 with V4. On the first blind test V4B missed the distinction in “I picked the cake and Liv paid for it at the bakery” (W0166). Improving the average did not solve this risk.
- **Time, income and edits.** V4B still referred a lunch at noon without a stated purchase (YF0205), a birthday check (YF0221) and a correction to a ticket total (YF0093). The seven second-test false referrals are four unclear messages, two unrelated messages and a correction.
- **Original Mac probe.** The six examples already appear in the 144 fixtures as R001–R006. All five classifiers labeled the coffee question as a question and “I bought two cartons for 30” as a purchase despite the unclear item. V4B abstained on the mixed bread and tea message. None can carry the earlier 45 into the coffee question because they have no cross-message state. This does not diagnose the Apple model's earlier behavior.

## Results by source

The numbers below again show **purchases found / false referrals**. A dash means there are no examples of that class. For the four purchase-only sources, precision is unmeasurable. For the two negative-only sources, recall is unmeasurable. The 144 ledger fixtures have only binary routing labels for this purpose.

| Prior set | Purchases / others | V2 | V3 public | V3 combined | V4 | V4B |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| V2 synthetic | 103 / 212 | 84 / 14 | 82 / 14 | 85 / 7 | 87 / 10 | 89 / 9 |
| Earlier synthetic | 260 / 760 | 220 / 31 | 214 / 31 | 233 / 36 | 233 / 37 | 239 / 36 |
| Ledger fixtures | 69 / 75 | 57 / 17 | 63 / 22 | 63 / 21 | 64 / 22 | 64 / 20 |
| CLINC150 | 0 / 85 | — / 0 | — / 0 | — / 1 | — / 0 | — / 1 |
| Held-out software accounts | 147 / 0 | 127 / — | 146 / — | 146 / — | 146 / — | 146 / — |
| Public language | 400 / 400 | 336 / 37 | 327 / 38 | 333 / 58 | 353 / 39 | 349 / 25 |
| Additional Tatoeba | 35 / 0 | 24 / — | 30 / — | 31 / — | 33 / — | 33 / — |
| Stack Exchange | 38 / 0 | 14 / — | 16 / — | 23 / — | 24 / — | 27 / — |
| Hardware descriptions | 7 / 0 | 5 / — | 5 / — | 6 / — | 6 / — | 7 / — |
| NLU++ banking | 0 / 117 | — / 10 | — / 8 | — / 8 | — / 7 | — / 5 |

These six slices are already included above. V4 and V4B each lost one purchase in the challenge subset relative to V3 combined. V4 also lost one in mobile. Neither meets a requirement of no recall loss on every subset.

| Slice | Purchases / others | V2 | V3 public | V3 combined | V4 | V4B |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Challenge | 24 / 216 | 20 / 6 | 20 / 9 | 23 / 9 | 22 / 11 | 22 / 10 |
| Mobile | 26 / 234 | 22 / 16 | 23 / 15 | 23 / 19 | 22 / 19 | 23 / 17 |
| Everyday | 80 / 180 | 65 / 2 | 66 / 3 | 71 / 4 | 71 / 3 | 76 / 6 |
| Contrast pairs | 130 / 130 | 113 / 7 | 105 / 4 | 116 / 4 | 118 / 4 | 118 / 3 |
| Language, price stated | 52 / 0 | 39 / — | 41 / — | 43 / — | 49 / — | 45 / — |
| Language, price missing | 348 / 0 | 297 / — | 286 / — | 290 / — | 304 / — | 304 / — |

## How selection worked

V4 adds 771 AI-written training pairs to V3 combined, bringing training to 11,062 messages. Each pair contrasts a completed purchase with another intent. Seven fits, five weight averages and the V3 combined fallback were compared using two development samples. The winning [lexical fit](../Intelligence/Results/v4_validation.json) uses V3 combined’s sparse word, sequence and character features, masks numbers and drops 25% of active features during training. Neither contextual features nor a separate pair-ranking objective beat it under the recall requirement. The repeated-context trial both doubles exposure to the new pairs and allows otherwise rare features through the frequency filter. It failed the recall requirement.

V4B adds 635 pairs about unclear references and payers, yielding 12,332 training messages. The seed, feature mapping procedure, training recipe and purchase threshold are the same as V4. We froze this single follow-up without selecting among variants. It failed the [original development requirement](../Intelligence/Results/v4b_validation.json). The original sample needed at least 80 of 85 purchases, the additional one at least 97 of 120. An improvement on the second cannot make up for a failure on the first.

| Development set | Purchases / others | V2 | V3 public | V3 combined | V4 | V4B |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Original | 85 / 313 | 77 / 4 | 72 / 3 | 80 / 4 | 80 / 4 | 75 / 8 |
| Additional | 120 / 208 | 93 / 22 | 89 / 21 | 97 / 22 | 103 / 16 | 107 / 15 |

The [initial protocol](https://github.com/osamaashahi/evermind-ledger/commit/8c4e050), [first blind set](https://github.com/osamaashahi/evermind-ledger/commit/9ada5bb), [development amendment](https://github.com/osamaashahi/evermind-ledger/commit/3418f98) and [V4 freeze](https://github.com/osamaashahi/evermind-ledger/commit/998be30) preceded the first evaluation. The [follow-up protocol](https://github.com/osamaashahi/evermind-ledger/commit/a48cf6b), [second blind set](https://github.com/osamaashahi/evermind-ledger/commit/a3e9d4d) and [V4B freeze](https://github.com/osamaashahi/evermind-ledger/commit/9b6a7ce) preceded the second.

## Recommendation

Keep V4 as the candidate that met both development requirements. Treat V4B as evidence worth investigating. Leave verification, corrections and the ledger unchanged. The next useful evidence is a separate model trained without access to these tests, followed by human-written English messages with independently reviewed labels. Measure the effect of any proposed routing change on already-correct payments and wrong ledger writes before enabling it.

### Independent experiment

Use the [standalone prompt](IndependentIntentPrompt.md) and a starter exported with the command below in an isolated conversation. Keep the report, repository, weights and test cases away from the other researcher until they return a frozen model. The starter provides only the 9,520 original V3 combined training examples and 398 original development examples with neutral IDs, credits and instructions. This supports a same-data comparison to V3 combined. V4 and V4B have additional training data, so comparing them does not isolate algorithm quality. No outside model contributed to these results.

## Run locally

From the checkout root with Python 3.11 or newer, use new output filenames. The [data guide](../Intelligence/V4/README.md) includes the training commands. The lab runs in a browser with JavaScript enabled. Text stays in the tab. No Apple Intelligence, Xcode or network access is needed.

~~~sh
python3 -B -S Intelligence/v4_evaluate.py --check
python3 -B -S Intelligence/v4_evaluate.py --followup --check --review V4-decisions.csv
python3 -B -S Docs/IntentLab/v4.py Evermind-Intent-V4.html
python3 -B -S Intelligence/independent.py Evermind-Independent-Starter.zip
~~~

The CSV contains all 3,364 evaluation messages by group and ID, each scored by five classifiers. It omits the original text. Match IDs using [the source files](../Intelligence/V3/README.md) and [V4 data](../Intelligence/V4/README.md). See the [earlier evaluation](IntentV3.md) for source limitations. The lab includes the fixed benchmark, all 12 sets and six overlapping subsets. It displays top-label accuracy only when meaningful and abstentions across all intents. The purchase scores are uncalibrated.

## Experiment design before training

Reduce the number of nonpurchases sent for expense verification without losing correct purchase referrals. The primary comparator is the frozen V3 combined model. Also run V2 and V3 public at their original thresholds. Count abstained purchases as misses. A referral is a classifier decision, never a ledger write.

**Research target.** Aim for at least 25% fewer false referrals than V3 combined and at least as many true referrals on the fixed 2,708 rows. This is a descriptive count across the exact same case list, with no claim that its mix resembles live traffic. Show the changes for every group, including any drop in recall. A clean sweep requires no recall loss on any purchase-bearing group. Report the new blind test separately. Do not count extra test messages toward the existing target.

- Keep all ten V3 evaluation groups and the original 398 development messages unchanged. Treat all prior results as known regressions. Report the combined 1,020 and each of its four underlying sets. Keep the binary ledger fixtures separate from ten-label accuracy.
- Use the V3 combined training partition plus new synthetic English contrast pairs. Focus on the speaker's role, time versus money, unclear purchases, rates, questions and corrections. Include purchases without a price. No inferred amounts, hard-coded region checks, external model calls or app changes.
- Use separate writing tasks for training, extra development and an unseen mixed test. The test writer receives only the label definitions and composition brief. AI authorship is disclosed. Hold related pairs together. Drop collisions with earlier partitions using both normalized text and number-masked tokens. Screen the blind set programmatically without reading its contents or predictions during model selection.
- Test sparse linear retraining, additional context features and weight averaging. Use the original and extra development sets only for selection. Require at least the V3 combined count of correctly referred purchases on each development set. Among eligible choices minimize total development false referrals, then prefer more recovered purchases and better ten-class accuracy. Include the unchanged V3 combined model as the fallback. Freeze the weights and cutoff before comparing on the old tests and opening the new blind test. Preserve unfavorable results.
- Show precision, recall, false referrals, correct top labels and abstentions where defined. Compare paired corrections and regressions. Report exact two-sided paired tests on changes to the negative decisions as a descriptive check only. The old tests informed the choice of failure categories and related messages may share authors. No statistical significance claim about deployment follows from these samples.
- Keep the independent AI challenge separate. Export only the previous training and development inputs with license notices, a label contract and a fixed response format. Keep all evaluation messages and the current method out of that bundle. Do not send anything to a third-party service.

### Development amendment before evaluation

The first four fits and their blends reduced development false referrals from 26 to 20 while catching 183 of 205 purchases, up from 177. This is a 23% reduction. Before opening either evaluation, add three lexical fits with an auxiliary pairwise ranking loss and two weight averages. The loss rewards a larger difference between purchase and the alternative intent on the purchase side of each of the 1,611 V3 and V4 training pairs. Features shared by both messages cancel in this update. Keep the same data, ranking criteria, recall floors and test target. Freeze the best eligible fit from the entire development run once.

### V4 result and one separate follow-up

The [frozen V4](https://github.com/osamaashahi/evermind-ledger/commit/998be30) scored 946 purchases and 115 false referrals, against 920 and 131 for V3 combined. This 12.2% reduction missed the target. V4 tied V3 combined on the 300 blind messages with 94 correct and 4 incorrect referrals. The V4 evaluation stays unchanged. Of 115 errors, 48 were labeled clarify and 21 were other payers. This breakdown motivates a **separate V4B experiment**. Neither the old 2,708 nor the original blind 300 will provide independent evidence for V4B. Preserve and report both as regressions.

Before collecting the follow-up results, fix one further run. Use the V4 winning lexical recipe, seed, data weights and 0.70 cutoff unaltered. Add only two independently drafted sets of synthetic contrasts on missing referents or price ambiguity and who paid. Use no test sentences or predictions as writing inputs. Train once, without a sweep or any choice among variants. Include the same two development checks and report any failure. Retain the same target versus V3 combined on the same fixed 2,708. Score all five models on a new AI-written mixed set from a separate writing task, with no examples, weights or scores supplied. Reserve it before filtering training duplicates. The original V4 blind result remains the primary unseen comparison for V4. The new set alone is unseen for V4B. No production changes follow from either experiment.
