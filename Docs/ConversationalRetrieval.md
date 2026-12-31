# Asking Evermind about spending

**QA pilot for fictional expenses.** The final independent test matched 86 of 120 turns. Check the preview and the source purchases before relying on a result. The app has no hosted inference, telemetry, new model download or third-party package for retrieval.

## Try a conversation

Start in a fresh ledger. Enter **Coffee 3, Tea 2**, confirm the currency, then enter **Coffee 5**. The day’s total is 10. Ask the following in one chat.

| Message | Expected result |
| --- | --- |
| How much did I spend on coffee today? | 8 from the two coffee purchases |
| How many times? | 2 purchases for the same item and day |
| What was the average? | 4 per recorded purchase |
| List those payments | Coffee 5 and Coffee 3, with their original sources |
| Compare coffee and tea today | 8 versus 2, a difference of 6 |
| And yesterday? | The same two items on the preceding civil day. Empty results show the gaps. |

Change the 5 to 7. Reopen the chat. The old answers must still show 8 and 4, and the comparison must still use 8 and 2. Ask again to see 10 for coffee. **View current spending** opens a live ledger filter. This does not rewrite chat history.

The text above **Send** shows the calculation, selected items and dates. The answer repeats the scope. When either scope looks wrong, rephrase with the exact stored item names and the intended date range. A clarification can be followed by a complete question.

## What the app understands

- Totals, lists, purchase counts, existence, average per confirmed purchase, highest and lowest payment, first and latest purchase, and a comparison of two spending totals. A count refers to purchases. It cannot answer how many litres were bought.
- Today, yesterday, weekdays, weekends, named months, explicit ISO dates, ranges with inclusive endpoints, rolling days and complete previous calendar periods. Weeks start Monday. “This month” runs through the day the message was sent. “Last 7 days” includes that day. “Previous 7 days” excludes it. A date uses the captured civil day even when the chat reopens after midnight.
- A follow-up can change an item, a date or the operation. For example, “Only tea”, “Include milk too”, “What about last month?” and “Which was the largest?” A comparison across periods can switch items. An item comparison can move to a new period.
- Exact item labels and the ledger’s existing verified spelling pairs. The slash commands remain available. Try **/spent milk, bread**, **/today** and **/yesterday**. Use the ledger filters for precise manual selection.

The ledger has no structured merchant, payer, budget, time-of-day or product-quantity field for these calculations. “At the pharmacy” could describe a merchant. “Parking fees” need not mean the item called “parking”. These cases can require rephrasing. Open-ended natural language remains fallible, including for omitted item names and ambiguous references. Never infer that a missing match means no expense occurred.

## How a reply is produced

1. [ConversationParser](../Evermind/Core/ConversationParser.swift) routes the preview and the stored message through the same English question path. [SpendingLanguage](../Evermind/Core/SpendingLanguage.swift) identifies the calculation and item selection. [QuestionDates](../Evermind/Core/QuestionDates.swift) resolves calendar expressions. A detected question with an unresolved scope requests clarification. A clarification has no executable query, receipt or draft.
2. [ConversationStore](../Evermind/Storage/ConversationStore.swift) reads the preceding message by capture order in the same chat. An explicit reference to both items may combine the preceding two compatible single-item queries. An unrelated entry or clarification breaks the chain. A delayed retry cannot borrow information from a later turn. No prior amounts are copied. The underlying confirmed ledger is shared across chats.
3. [SpendingReader](../Evermind/Storage/SpendingReader.swift) reads both sides of a comparison in one transaction. [SpendingAnalysis](../Evermind/Core/SpendingAnalysis.swift) uses integer minor units, rounds averages once to nearest with ties to even, retains equal extrema, and separates currencies. Only a shared currency with complete evidence gets a difference. Ties in purchase day use original receipt order, so editing an older purchase does not make it the latest.
4. The answer stores the exact source revisions, totals and gaps. Reopening verifies those revisions. An older saved scope with no operation decodes as a total. The schema remains at v6. V13 still has one role in the purchase flow, proposing a draft for review.

## Evidence and limits

The five test files contain **749 synthetic English turns in 294 dialogues**, with 455 turns after the opening question. They were written by AI agents for this pilot. They provide no estimate of performance on customer messages. Each group starts with an isolated SQLite copy of a fictional ledger. Two vocabularies cover 30 labels. The date is fixed at Thursday, 18 June 2026, with a separate suite for leap dates and other calendar boundaries.

[RetrievalDialogueTests](../EvermindTests/RetrievalDialogueTests.swift) runs the real send path with suggestions enabled. Each follow-up sees only what the app actually saved. A turn is exact if it selects the expected operation, item set, start and end dates and both comparison scopes, or requests an expected clarification. The test independently computes the contributing receipts and amounts for the selected scope, checks that no suggestion, draft or purchase was created, and reopens the database to check saved answers. A correct calculation for a misunderstood question still scores as a wrong answer.

### Final independent measurement

The parser was frozen before scoring **RetrievalLocked.tsv**. Its wording was kept out of the parser revisions. Five of the 120 messages repeated earlier wording after punctuation and case normalization. Of the other 115, 82 matched exactly.

| Subset | Exact turns | Incorrect answers | Missed turns | Answer precision | Answer recall |
| --- | ---: | ---: | ---: | ---: | ---: |
| Opening questions | 47/60 | 6 | 7 | 44/50 | 44/57 |
| Subsequent questions | 39/60 | 8 | 13 | 31/39 | 31/50 |
| All | 86/120 (71.7%) | 14 | 20 | 75/89 (84.3%) | 75/107 (70.1%) |

The 86 exact turns include 75 correct answers and 11 appropriate clarifications. Of the 14 wrong answers, 12 chose the expected operation with an incorrect scope. Two answered questions that needed clarification. The other 20 missed turns gave no answer. No question created a payment or expense draft. This is below the 98–99% goal.

### Regression results

The other four files influenced implementation. Their final 621/629 exact turns (98.7%) measure repeatability on familiar cases. The first measurements below used successive parser versions. They must not be pooled into one estimate of generalization.

| Set | First measurement | Final replay | Wrong answers on replay |
| --- | ---: | ---: | ---: |
| Development, used during design | 240/249 | 249/249 | 0 |
| Holdout, first blind run at e466043 | 107/160 | 156/160 | 0 |
| Fresh | 92/120 | 120/120 | 0 |
| Unfamiliar, second item vocabulary | 62/100 | 96/100 | 0 |

The eight remaining misses requested clarification. They cover descriptions such as “bus trips” and “parking fees”, possible merchant references, and dependent follow-ups. The original 144-message expense fixture was preserved. Of its 19 questions, 16 now return exact answers and three ask for clarification. Purchases still require the same confirmation steps.

## Q4 conversational recovery

The [Q4 study](../Intelligence/Query/Q4/README.md#results) keeps a one-turn pending question separate from answered history in the research process. It scores 131/200 on the new recovery tests, against 97/200 with pending memory disabled and 94/200 for Q3. Only 14 of 38 targeted pairs received both an appropriate clarification and an exact answer on the next turn. The existing parser remains in the app.

The [eleven-set comparison](../Intelligence/Query/Q4/metrics.md) shows 89.93% exact turns, 95.14% answer precision and 88.86% answer recall. Q4 sometimes drops a missing item or reverses the requested order of a comparison. The two human sources cover single questions and [unsupported banking dialogues](../Intelligence/Query/Q4/Human.md). Human-written spending conversations with independently confirmed answers remain an evaluation gap.

## Q3 joint query scoring

The [Q3 report](../Intelligence/Query/Q3/README.md#results) covers all eight earlier sets, 60 fresh three-turn synthetic chats and 150 public crowd-written questions. Q3 scored 1,354/1,458 exact turns (92.87%), with 94.96% answer precision and 92.93% answer recall. It reduced wrong answers from Q2’s 114 to 60, largely by recognizing requests that need clarification. It gave four fewer correct financial answers. On the new conversations it got 86/120 follow-ups and 33/60 whole chats right.

The app continues using its current parser. The trained scorer and its combination with Q2 remain research experiments. The public data contain no linked follow-ups. Their Evermind labels received AI review. The [annotation and attribution notes](../Intelligence/Query/Q3/APublic.md) describe earlier use in the expense-intent work. Treat these ten sets as regressions for future iterations.

## Q2 verification

The [Q2 report](../Intelligence/Query/Q2/README.md#results) compares the app, both Q1 variants and a verifier trained on held-out predictions. On the seven original datasets Q2 tied the Q1 hybrid at 925/948. On a new independent set it scored 159/180, versus 153 for the hybrid, 161 for Q1 alone and 113 for the app. In six supported requests on the new set, the verifier lacked a correct choice. The verifier stays in research while the shipped parser continues to handle spending questions.

## Specialized query model

The [Q1 experiment](../Intelligence/Query/README.md#results) trained a structured model on 2,816 separate synthetic turns. Its output specifies one supported calculation or asks for clarification. The same ledger code selects receipts and calculates amounts.

Q1 alone scored 176/180 on a new blind set, compared with 152 for the current parser. The hybrid scored 113/120 on Locked, compared with 86 for the parser. It also introduced five incorrect totals on questions that the app correctly declined to answer on the four regression sets. Both experimental routes remain outside the app. Run `bash Scripts/check-query-model.sh` to reproduce the comparison.

## Earlier operation classifier

The [standard-library experiment](../Scripts/evaluate-retrieval-intent.py) uses word and character features with a class-balanced linear classifier. It predicts only an operation. It cannot resolve a date, select an item, verify a payment or authorize a write. Five-fold evaluation by complete dialogue on the 249 development turns produced 140/249 correct intents using only the current message and 143/249 with prior text. The latter recognized 6/26 required clarifications.

After freezing the parser, we trained the same contextual classifier on all 629 regression turns. On the final 120 it recognized 102/120 operations (85.0%) and 8/13 required clarifications. The parser recognized 98/120 operations (81.7%) and 11/13 required clarifications. Both operation scores ignore scope. These results do not justify giving the learned classifier control of financial answers. Its weights are discarded. No V13 retraining was needed.

The most useful next test is a separately written, consented set of real user questions with explicit intended items, dates and operations. Compare scope selection and appropriate clarification on whole unseen conversations. Keep payment evidence and arithmetic under the ledger’s control.

## Reproduce locally

Run from the repository root with Swift 6, system SQLite and zlib headers, and Python 3.12. The checkpoint script also uses Node.js 22 or newer.

    swift test --filter RetrievalDialogueTests
    swift test --filter 'ConversationalRetrievalTests|QuestionDateTests|SpendingAnalysisTests'
    python3 -BS Scripts/evaluate-retrieval-intent.py
    python3 -BS Scripts/evaluate-retrieval-intent.py --locked
    bash Scripts/check-conversation.sh --full
    bash Scripts/query-joint.sh check
    bash Scripts/query-recovery.sh check

Use EVERMIND_RETRIEVAL_DETAILS=1 for per-turn mismatches on regression sets. Preserve the final set for comparison. A green test indicates that safety checks and regression floors passed. It does not certify production accuracy. The SwiftUI walkthroughs in [PurchaseFlowTests](../EvermindUITests/PurchaseFlowTests.swift) require Xcode and an iPhone Simulator.
