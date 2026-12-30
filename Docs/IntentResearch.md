# Evermind Intelligence · first experiment

**Decision · Keep the classifier in tests.** In the supplied-proposal test, a filter on every message would block 12 of 54 correct purchase outcomes. [See the results](#first-run) or [reproduce the experiment](../Intelligence/README.md). The Swift scorer belongs to the test target. A prediction cannot start an interpretation, commit an expense, change a preference or alter an answer.

## Try a sentence offline

Run the following commands from the repository root on a Mac with Python 3.11 or newer. Choose an unused output filename.

~~~sh
python3 -B -S Docs/IntentLab/build.py ~/Downloads/Evermind-Intent-Lab.html
open ~/Downloads/Evermind-Intent-Lab.html
~~~

The [interactive report](IntentLab/report.html.in) embeds the frozen model and synthetic predictions. It checks browser score parity before displaying results. Try a fictional sentence or change a few words in a missed purchase. The cutoff chart is independent of the message inspector. Both work offline with JavaScript enabled. The file has no ledger access or network requests.

## Question

Can a small, in-house English classifier recognize the speaker's intent before asking an extractor for item and price spans? The preceding [Mac run](Acceptance.md#step-1c--first-live-mac-evaluation--30-december-2026) selected purchase on every raw input. The app still protected the ledger. Keep those checks. A model alone cannot fix the 15 valid purchases deferred even with supplied answers.

## Label contract

Each row is one isolated message. Explicitly targeted replies, confirmations and active corrections need application context outside this experiment. The names below describe a routing suggestion only.

| Label | Meaning | Suggested next step |
| --- | --- | --- |
| purchase | The speaker completed a purchase. Include deliberate shorthand, explicit independent purchases and a clear purchase missing a price. | Extract exact spans, verify the full text and ask for any missing price. |
| question | Query of the speaker's spending history. | Resolve the scope, then query the ledger. |
| correction | Request to edit, undo or remove an existing entry. | Identify the entry and confirm the change. |
| quote | Price, offer or estimate with no payment. | Keep it out of spending. |
| plan | Intended, hypothetical or outstanding payment. | Do not count a planned expense. |
| other_payer | Someone else paid. | Keep it out of the speaker's spending. |
| refund | Actual return, refund or reimbursement. | Review the relationship to the original entry. |
| denial | Explicit nonpayment, declined or cancelled transaction without refund. | Keep it out of spending. |
| clarify | Unresolved price basis, rates, shares, bare amounts, unclear referents or mixed actions. | Ask a targeted question. |
| other | Unrelated conversation, income, transfers or unsupported requests. | Leave the ledger unchanged. |

Treat an explicit correction as an edit even if it names a new amount. A spending query takes precedence over a purchase verb in a question. A completed refund differs from a plan to return an item. Use clarify for a purchase whose price might mean each or total. An abstention is separate from that semantic label. It means the model has insufficient evidence.

## Experiment protocol

1. Author at least 500 synthetic English seed messages. Generate 3,000–5,000 examples inside training only. Keep variants of each seed together. Log provenance and validate labels, placeholders, duplicates and split boundaries. Never import personal ledger data.
2. Compare a count-based baseline and two linear classifiers with different text features. Train on CPU using the Python standard library. No external inference or third-party packages.
3. Use separately authored validation messages to choose the model and threshold. Prefer zero false purchase referrals on validation, then maximize recovered purchases. Break ties using macro F1 across the ten labels. Keep low-confidence purchases out of automatic routing. Report both unthresholded classification and selective routing. A high model score is not a verified probability.
4. Freeze the model before scoring the independent challenge or the 144 existing regression messages. Report false purchase referrals, missed purchases, coverage and confusions, including failures. Keep synthetic tests distinct from future human-written blind evaluation.
5. Export the selected weights and check Swift against Python across every score and decision on the challenge set. Observe the same messages alongside the actual ledger after it settles. The control, verification rules and posting path stay unchanged.

All current examples are synthetic. Similar wording and topics can occur between authors. Human review by independent contributors, private opt-in data collection and device testing are separate requirements before a production decision. Even zero observed errors on a sample would not establish zero risk.

## First run

The selected model recognizes enough expense language to justify further study. **Keep the current Send path unchanged.** A purchase suggestion means “consider extracting a payment.” It says nothing about the correct price, the currency, who paid or whether a new write is safe.

The [training data](../Intelligence/Data/README.md) comprise 810 AI-authored English patterns expanded into 4,860 messages. Normalizing numbers leaves 4,010 distinct token sequences. There are 200 separate validation messages. We expanded the training set after reviewing validation results. The final validation scores reflect that development work. The [model freeze](https://github.com/osamaashahi/evermind-ledger/commit/04aa024) precedes the first scoring of the separate challenge and existing regression cases.

### Selection on validation

| Candidate | Top intent correct | Macro F1 | Purchase cutoff | Purchases found | Incorrect referrals |
| --- | ---: | ---: | ---: | ---: | ---: |
| Naive Bayes | 169 / 200 | 0.841 | 0.999 | 7 / 20 | 0 / 180 |
| Word and word-pair classifier | 165 / 200 | 0.821 | 0.70 | 8 / 20 | 0 / 180 |
| Word and character classifier | 165 / 200 | 0.822 | 0.55 | 13 / 20 | 0 / 180 |

The word and character classifier recovered the most purchases at the same observed false referral count. It uses 13,777 features. Its scores sum to one and are uncalibrated. Top intent is the highest score before applying cutoffs. The model abstains if the top score falls below 0.55 for purchases or 0.50 for any other intent. A purchase missed through abstention still counts as missed.

### Unfamiliar messages

| Set | Top intent correct | Purchases found | Incorrect referrals | Abstained |
| --- | ---: | ---: | ---: | ---: |
| Balanced | 186 / 240 | 17 / 24 | 3 / 216 | 46 |
| Short and noisy | 181 / 260 | 15 / 26 | 6 / 234 | 64 |
| Everyday payments | 209 / 260 | 54 / 80 | 5 / 180 | 38 |
| Paired wording | 180 / 260 | 70 / 130 | 3 / 130 | 57 |
| **All** | **756 / 1,020** | **156 / 260** | **17 / 760** | **205** |

- **Ten intents.** Top-label accuracy was 74.1% with macro F1 of 0.738. After cutoffs, 680 of 815 non-abstaining decisions matched the exact intent. The classifier abstained on 205 messages, including 57 purchases.
- **Purchase routing.** Precision was 156 / 173 (90.2%). Recall was 156 / 260 (60.0%). The 17 false referrals included ten messages needing clarification, five payments by someone else, one denial and one unrelated message. None of the 85 spending questions was routed to purchase.
- **Paired wording.** Both sides of 67 / 130 pairs went to the correct purchase or hold path. Hold includes abstention. Both top labels were correct for 65 pairs. Requiring both exact decisions after cutoffs reduced that count to 54.
- **Cutoff sensitivity.** A cutoff of 0.90 would have found 60 purchases with one incorrect referral. At 0.99 the model would have found five with none incorrect. These are post-evaluation diagnostics. We kept the original cutoff.

The classes were deliberately sampled and the pairs are related. The pooled rates describe this synthetic set. They cannot predict a person's real-world error rate.

### What the ledger did

[The Swift tests](../EvermindTests/LedgerEvaluationTests.swift) start each message in a separate temporary SQLite store with the same four seeded purchases. They send it through the app's session, wait for completion and compare the resulting snapshot to a second database reader. The test-only classifier observes the text after the operation. It cannot influence the result.

For all **1,020 unfamiliar inputs**, with the interpreter unavailable, the ledger posted one purchase message and made zero posts for the 760 negative cases. It attempted 126 interpreter calls, including 34 for negative cases. Among messages which bypassed the interpreter and produced no post, the classifier highlighted 81 valid purchase candidates alongside ten incorrect ones. These data have intent labels only. They cannot establish exact items, totals or how many of the 81 could be recorded.

The **144 original cases** have explicit ledger expectations. There are 69 purchase inputs and 75 that must avoid a new purchase, including malformed prices. The classifier referred 52 purchases, missed 17 and incorrectly referred 13. Eight of those 13 are in the invalid-input group. The [previous Mac run](Acceptance.md#step-1c--first-live-mac-evaluation--30-december-2026) referred all 144 in a raw Apple extractor trial. That extractor also had to generate the purchase details. Comparing routing here does not establish end-to-end superiority.

| Original 144 cases | Interpreter unavailable | Supplied proposals |
| --- | ---: | ---: |
| Exact purchase outcomes | 27 / 69 | 54 / 69 |
| Correct / deferred questions | 13 / 6 | 13 / 6 |
| False posts, wrong entries, wrong answers or invalid states | 0 | 0 |
| Existing exact purchases a universal filter would block | 6 | 12 |
| Existing exact purchases an interpreter-only filter would block | 0 | 6 |
| Deferred purchases the classifier would refer | 31 | 10 |

The supplied control provides reference items for purchases and a deliberately untrusted proposal for other messages reaching the interpreter. A purchase filter on the interpreter alone would reduce requests from 50 to 34. It would avoid eight nonpurchase calls at the cost of six already correct purchases. The ten deferred messages flagged in the supplied run still failed routing or verification. No additional captured payments have been demonstrated.

### Cases worth reading

| ID | Text | Observation |
| --- | --- | --- |
| R004 | How much did I spend on coffee? | Correctly classified as a question. This classifier has no previous prompt or amount output. The earlier Apple order experiment found no evidence of copying 45. |
| R001 | I paid 8 for coffee. | Clarify scored 0.513 against 0.476 for purchase. The learned word pairs “paid #” and “# for” favor clarification. A basic paid expense can be missed. |
| R005 | I bought two cartons for 30. | Purchase scored 0.914 despite the missing item and unclear pricing. Keep the independent verifier. |
| E132 | Insurance paid the full cost of my eye exam. | Purchase scored 0.888. The speaker received a service but someone else paid. |
| R133 | Parking -5 | Signed and unsigned amounts can share the same features. Keep amount validation, currency precision and locale parsing separate. |

### Reproduction and next decision

[GitHub checks](https://github.com/osamaashahi/evermind-ledger/actions/runs/52700145507) retrain all candidates, check the frozen weights and fixtures, then run Swift with system SQLite. Swift agreed with Python on every top label, cutoff decision and all 11,640 scores to within 1e-9 across 1,164 inputs. Reproducing the arithmetic establishes portability. It cannot establish that the labels are right.

The successful workflow at `5e4d555` used Xcode 26.3 and an iPhone 17 Pro Simulator on an Intel Mac runner. GitHub could not assign the two earlier Arm runners. The 31 Python tests passed. On Linux, 104 Swift tests passed and five skipped. On the Simulator, 88 unit tests passed, five skipped and all six UI walkthroughs passed. Both suites skip live Apple model checks in these environments. The unsigned device targets compiled. Physical iPhone behavior and live Apple Intelligence on the new experiment remain unverified.

Use the [run instructions](../Intelligence/README.md), [validation sweep](../Intelligence/Results/validation.json), [held-out counts](../Intelligence/Results/evaluation.json) and [individual decisions](../EvermindTests/IntentResearch/Assets/IntentParity.json) to audit the result.

For the next experiment, keep these cases as regression tests. Ask independent English speakers to write fictional messages before showing examples or scores. Keep each author's messages together and reserve unseen authors for a final evaluation. Have two reviewers label intent, payer, actual payment, item and amount spans, ambiguity and expected ledger effect. Resolve disagreements before revealing predictions. Do not collect real receipts or private transaction histories.

Measure a review suggestion separately from a filter. Restrict it to cases the current app already defers. Count which additional purchases can be verified exactly, which require one specific clarification and which incorrect suggestions reach a person. Preserve every existing correct entry and continue to fail tests for wrong writes or answers. Compare against live Apple results on the same fresh inputs and test latency, protection and recovery on physical hardware before changing the app.
