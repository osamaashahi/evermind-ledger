# Evermind Intelligence V2

**Decision · Keep V2 in tests.** Accuracy and purchase recall improved on the fresh synthetic test. Precision fell. No purchase was enabled by this model. [Reproduce the measurements](../Intelligence/V2/README.md) or [prepare the human study](Study/README.md).

## Paired results

Both frozen models saw the same messages. The new evaluation contains 103 purchase and 212 other messages from a separate AI writing task. Of the 320 messages authored, five repeated earlier wording after normalization and were excluded before scoring. The selection protocol and [frozen weights](https://github.com/osamaashahi/evermind-ledger/commit/dd3928a) preceded evaluation.

| Fresh synthetic set | V1 | V2 | Observed change |
| --- | ---: | ---: | ---: |
| Correct top intent | 233 / 315 (74.0%) | 272 / 315 (86.3%) | +12.4 points |
| Macro F1 across ten intents | 0.741 | 0.869 | +0.128 |
| Purchase recall | 51 / 103 (49.5%) | 84 / 103 (81.6%) | +32.0 points |
| Precision of purchase suggestions | 51 / 58 (87.9%) | 84 / 98 (85.7%) | −2.2 points |
| Incorrect purchase suggestions | 7 / 212 | 14 / 212 | 7 more |
| Missed purchases | 52 | 19 | 33 fewer |
| Abstentions across all labels | 69 | 19 | 50 fewer |

Changes use unrounded rates. Top intent means the highest of ten scores before applying thresholds. Routing applies the purchase cutoff and counts a purchase abstention as a miss. V2 corrected 53 top-label errors and introduced 14. It recovered 35 purchases that V1 missed and lost two that V1 found. It avoided three incorrect referrals and introduced ten. This meets the accuracy and recall targets and misses the precision target.

The 14 false referrals include five unclear messages, two payments by others, two estimates, two refunds, two unrelated messages and one plan. “I paid 8 for coffee.” now routes correctly. “I bought two cartons for 30.” still triggers a purchase suggestion. So do “cleaner 25/hr” and “kyle paid for parking 8”. These errors require price-basis and payer checks. A spending question remains a query even if a prior turn contained an amount.

### What the comparison can establish

| Separate evidence | V1 | V2 |
| --- | --- | --- |
| Original 1,020 synthetic messages | 74.1% top accuracy, 60.0% recall, 90.2% precision | 85.4% top accuracy, 84.6% recall, 87.6% precision |
| Original 144 ledger cases | 52 / 69 purchase referrals, 13 incorrect | 57 / 69 purchase referrals, 17 incorrect |
| 85 public human-written nonpurchases | 59 correct top labels, zero purchase referrals | 82 correct top labels, zero purchase referrals |

The original sets informed development. The 144 cases include invalid amounts and measure purchase versus hold only. On the selected CLINC150 messages only four of ten intents occur. They are scenario responses or paraphrases, with unknown speaker overlap, and do not measure purchase recall. Do not pool these sources. No claim about user-level reliability follows from these rates.

Synthetic wording can repeat even with separate authors. After masking numbers, 12 fresh messages were one token substitution from a training or development message of the same length. In a descriptive check excluding those 12, accuracy moved from 73.6% to 86.5%, recall from 50.0% to 80.6% and precision from 89.1% to 85.9%. The main table keeps all 315 messages. Some labels require judgment. B140 infers payment from a completed haircut. B144 sends an explicit half-share to clarification. Independent reviewers should adjudicate these boundaries before any rollout.

### Why this model was chosen

Training used 6,555 messages, including 4,860 original expansions, 1,539 new AI-authored messages and 156 selected crowd-written negatives. Only those last 156 came from human writers. See [origins and exclusions](../Intelligence/V2/README.md). After the first development comparison, 201 additional examples addressed cash withdrawals, transfers, rates and ambiguous payer roles. These are included in the counts. The 398 development messages influenced training coverage and model choice. They do not supply the headline results.

| Development results | Correct top intent | Purchase cutoff | Purchases found | Incorrect referrals |
| --- | ---: | ---: | ---: | ---: |
| Frozen V1 | 313 | 0.55 | 43 / 85 | 3 |
| More data with the original fit | 365 | 0.60 | 73 / 85 | 3 |
| Weighted and averaged | 364 | 0.65 | 77 / 85 | 4 |
| Weighted with dropout | 368 | 0.85 | 60 / 85 | 3 |

The selected weighted model had 95.1% precision on development and only 85.7% on the new synthetic messages. The cutoff was kept fixed. The model format still uses ten linear scores and 17,571 active features. Only the test bundle receives the research assets.

[Development report](../Intelligence/Results/v2_validation.json) · [Paired counts and IDs](../Intelligence/Results/v2_evaluation.json) · [Scores for each case](../EvermindTests/IntentResearch/Assets/IntentV2Parity.json)

## Measurement plan

The goal is to catch more completed purchases while improving exact intent recognition and protecting precision. Keep V1 frozen. Use the same ten [intent labels](IntentResearch.md#label-contract) and the same meaning of abstention. A referral sends text for consideration. It cannot approve an expense.

1. Add reviewed subsets of separately sourced, licensed English messages. Distinguish human-written data, AI-written scenarios and slot expansions in every report. Do not collect personal payment histories. Collect new human purchase descriptions only with explicit consent.
2. Train on the V1 training partition and new training material. Keep all evaluation examples out of optimization. Check case, punctuation and number-normalized duplicates across splits. Treat the original 1,020 and 144 as known regressions. Their errors have already informed V2.
3. Compare a data-only change with a different fit. Select candidates and purchase cutoffs on development messages alone. Prefer higher purchase recall subject to a precision constraint and measure ten-class top-label accuracy separately. Keep a 0.50 confidence floor for other intents. Record the selected parameters before opening the new test.
4. Score frozen V1 and V2 on identical rows. Report false referrals, missed purchases, abstentions, precision, recall, top-label accuracy and paired changes. On a new separately authored set, aim for at least five percentage points more accuracy and 15 points more recall without lower observed purchase precision. These are research goals, not release criteria. Exclude duplicate messages from the new test before scoring either model. Evaluate public negatives separately. Never count them as proof of purchase recall.
5. Keep inference outside the production app. Check Swift portability and the existing ledger in shadow mode. A release decision needs independent human purchase inputs, exact verified ledger outcomes and physical device measurements. If the new test reveals weaknesses, leave its scores intact and reserve fresh data for the next decision.

### Where to get original human messages

For completed expenses, recruit English speakers who write messages in their own words using fictional situations. Start with consenting volunteers or a paid study. Avoid showing suggested sentences, model outputs or previous responses. Keep writers separate across training, development and blind evaluation. Randomize amounts, scenarios and input style. A spoken response transcribed by the writer's keyboard is useful alongside typed responses. Ask for no real transactions, account details, names or receipts.

The [CLINC150 authors](https://github.com/clinc/oos-eval) collected English dialogue by asking crowd workers to respond to scenarios or paraphrase prompts. Its spending questions and other nonpurchase messages can help with false referrals. It does not supply the completed-purchase descriptions needed for the main recall test. Its [CC BY 3.0 license](https://creativecommons.org/licenses/by/3.0/) requires attribution. Keep authorship and transformed label information with any subset.

## Fixed comparison

Compare V1 with the same word and character model retrained on all additional data. Compare two further fits in which each new message has weight three relative to one slot expansion. Both bound the influence of long messages and average the last four epochs. One also drops a random 25% of active features during training. Inference uses exactly the V1 feature format and has no language-specific exception lists. The version field in the serialized model identifies the feature format.

Select the cutoff that recovers the most purchases at observed development precision of at least 95%, then prefer fewer false referrals and a lower cutoff. Reject a candidate with no eligible cutoff. Choose the candidate maximizing the sum of development accuracy and purchase recall, then macro F1 and fewer false referrals. Score the old and new development messages together. This precision target is a selection rule for the experiment. Only the unseen set can show how well it generalizes.

## Data and privacy

Use the [English writing study](Study/README.md) for original expense descriptions. The templates include 80 fictional situations, permission choices, an offline handout generator and separate reviewer records. Copy the folder out of the public repository first. Never fill in private responses inside Git. Recruit through a research panel such as [Prolific](https://github.com/prolific-oss/AI-Task-Builder-Free-Text-Collection) after setting contact, pay, withdrawal, retention and commercial-use terms. An alternative is an opt-in test group that writes fictional examples without seeing the model. Keep consent and compensation records separate. No recruitment or payment is part of this experiment.

[CLINC150](../Intelligence/V2/ATTRIBUTION.md) supplied the public nonpurchase examples. [BANKING77](https://github.com/PolyAI-LDN/task-specific-datasets#banking) covers banking support. [MASSIVE](https://github.com/alexa/massive) covers multilingual assistant tasks. Neither provides evidence of recognizing completed personal payments in Evermind. Do not infer intent from statement rows, scrape financial posts, or present AI-authored data as human messages.

## Run locally

Use the [reproduction commands](../Intelligence/V2/README.md) for training and evaluation. From a Mac checkout, use these commands to render a standalone comparison and run the Swift checks. The HTML must be a new filename. The checks stay outside the production app.

~~~sh
python3 -B -S Docs/IntentLab/build.py --compare ~/Downloads/Evermind-Intent-V2.html
open ~/Downloads/Evermind-Intent-V2.html
swift test --filter IntentShadowTests
swift test --filter LedgerEvaluationTests.testFreshMessagesInOfflineLedger
bash Scripts/evaluate.sh --controls
~~~

The browser compares model predictions locally and never records a payment. The optional [live Mac trial](InterpretationProbe.md) still uses the app's Apple interpreter, with the frozen classifiers observing only after the Send has finished. Its 144 cases differ from the new synthetic input set.

## Observed ledger effects

The [Swift tests](../EvermindTests/LedgerEvaluationTests.swift) score both classifiers after the ledger settles. They never change a live Send, question, verified price or database mutation. The Swift V2 implementation reproduced all 15,640 Python scores across 1,564 messages to within 1e-9, with identical top labels and routing decisions. Browser comparisons also reproduce the reference scores.

With the Apple interpreter unavailable, 315 new inputs produced zero posts and 33 attempted interpreter calls. Among messages bypassing the interpreter, V2 suggested further inspection for 61 purchases and 11 other messages. This test has no reference totals. The 61 require further review before any recovery can be counted.

The original 144 cases use explicit ledger expectations. With supplied proposals, the current pipeline gets 54 purchase outcomes exactly right. With the interpreter unavailable, it gets 27 right. Neither run produced a false post, wrong entry, wrong state or wrong answer.

| Hypothetical filter on the supplied control | V1 | V2 |
| --- | ---: | ---: |
| Already correct purchases blocked by checking every input | 12 / 54 | 9 / 54 |
| Already correct purchases blocked by checking only interpreter calls | 6 / 54 | 1 / 54 |
| Interpreter calls that would remain | 34 / 50 | 39 / 50 |
| Nonpurchase calls avoided | 8 | 9 |
| Deferred purchases highlighted by the classifier | 10 / 15 | 12 / 15 |

V2 can block straightforward multi-item shorthand such as “Milk 200, Bread 100”. Keep the working deterministic path intact. The writing pilot includes multiple purchases with individual amounts, one combined total and ambiguous unit rates across disjoint scenario groups. For a subsequent product trial, measure a review hint on already-deferred cases separately from automatic recording. Never infer recovery from the number of hints. Require exact amounts, ownership and ledger effects.

## Verification record

[GitHub Actions run 52709497453](https://github.com/osamaashahi/evermind-ledger/actions/runs/52709497453) passed on revision `62d6c6c` using Xcode 26.6 and an iPhone 17 Pro Simulator. The Linux Swift suite passed 106 tests with five skipped. The iOS suite passed 90 unit tests with five skipped, plus six UI walkthroughs. The unsigned physical-device targets compiled. Live Apple Intelligence and physical iPhone behavior remain untested for V2.

In the source archive, 25 SQL tests, ten research tests and four private-cohort checks passed. Training reproduced both frozen models, both evaluation reports and the offline HTML comparison. The [study](Study/README.md) includes an organizer draft only. No participants have been recruited and no study responses are present.
