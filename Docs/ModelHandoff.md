# Sumrise model handoff

**Resume with V13 for expense drafts and Q4 as the question research baseline.** Q5 is the latest question experiment. Keep its trained weights and failure analysis. The iPhone app still uses its Swift question parser. The app does no training on personal journals.

## What runs on the phone

| Area | Active path | Safety boundary |
| --- | --- | --- |
| Direct entry | `ConversationParser`, `ExpenseSuggestion`, `DaybookLanguage` | The Daybook input bar shows the parsed lines before saving. Unpriced entries stay pending. |
| Harder purchase sentences | `V13Runtime` loads the packaged JavaScript and weights. `V13Suggestion` verifies the original text and price. | The result is an editable draft. A timeout or invalid prediction leaves manual review available. Only explicit confirmation can save a suggestion. |
| Spending questions | `SpendingLanguage` and `QuestionDates` resolve scope. `SpendingReader` computes answers from confirmed revisions. | Keep named items, dates and currencies separate. Ask for clarification when scope is unclear. Never let a model write SQL or invent an amount. |

The bundled files are [EvermindV13.js](../Evermind/V13Assets/EvermindV13.js) and [EvermindV13.weights](../Evermind/V13Assets/EvermindV13.weights). Update the [exporter](../Scripts/export-v13.py) and its sources when changing the model. The frozen package is generated. The Apple system model stays in the evaluation target.

## What we measured

* **V13** jointly scored purchase candidates and the option to hold for review. On 3,256 labeled messages it found 677 exact proposals, made 129 false proposals and missed 132. F1 was 83.8%. It gained six correct and eight false proposals over V12. This is why a broad V14 refit was paused. [Evaluation and limitations](IntentV13.md)
* **Confirmation pilot** ran 144 synthetic messages through the local Swift and JavaScriptCore path. Four of 37 drafts came from V13. The replay counted 64 exact entries, five deferred entries and zero false postings. A separate set of 972 non-purchases yielded zero model drafts. These provide regression checks, not a guarantee on new messages.
* **Q5** tried reranking corrections to item, period and operation across turns. On 1,858 turns Q4 scored 88.86% exact with 85 wrong answers. Q5 scored 87.03% with 116 wrong answers. The correct candidate was absent in 187 of 241 Q5 errors. Keep [Q5 weights](../Intelligence/Query/Q5/weights.json), [training record](../Intelligence/Query/Q5/training.json), [coverage analysis](../Intelligence/Query/Q5/coverage.md) and the [Q4 baseline](../Intelligence/Query/Q4/README.md) together.
* **Shipping parser** got 86 of 120 held-out turns exactly right in its separate regression suite. It gave 14 wrong answers and missed 20. Check the interpreted scope and source rows before trusting a result. These scores come from different test sets and should not be compared as if they were one leaderboard.

## How to resume

Use Swift 6, SQLite and zlib development headers, Python 3.12 and Node 22 or newer. Run from the repository root.

```sh
# Verify the frozen export, runtime and end-to-end confirmation path.
python3 -BS Scripts/export-v13.py --check
python3 -BS Scripts/check-v13.py
bash Scripts/check-v13-runtime.sh

# Check the existing question models without replacing them.
bash Scripts/query-improvement.sh validate

# Train a development candidate under .build/query/q5.
bash Scripts/query-improvement.sh fit

# Refit and compare the complete frozen experiment.
bash Scripts/query-improvement.sh check
```

The runtime check requires macOS or JavaScriptCoreGTK 4.1 development headers on Linux. [V13 reproduction](../Intelligence/V13/README.md) covers rebuilding folds, checking the control, retraining and comparing the labeled data. The optional historical sweep needs the original external classifier submission. [Q5 reproduction](../Intelligence/Query/Q5/README.md) describes the selection protocol and output files.

Earlier modules still supply data splits, licenses, candidate generation, frozen components, regression controls and training folds. V13 uses earlier networks and V12 evidence. Q5 validates the older question models in sequence. Removing those directories would break reproduction. Only the packaged V13 assets are included in the app.

## Next work

1. Start from Q4. Improve candidate generation for missing items, pronouns, payment conditions and user corrections. Check the first failure in each chat separately from mistakes it causes later.
2. Keep a named filter when the user changes only a date or metric. Require explicit evidence before widening to all spending. Track wrong answers, lost filters, missed answers and full-chat success.
3. Reserve independently written, unseen dialogues before changing selection rules. The existing challenge sets are now regression material. Freeze a candidate before comparing it with the baseline.
4. For V13, collect synthetic examples of missed or incorrect drafts, have reviewers label them independently and measure false proposals before fitting again. Keep confirmation mandatory. Do not train on real journals, exported backups or crash logs.
5. Before rollout, check cold startup, memory pressure, timeout, lock and late completion on actual iPhones. Require a joint improvement in correctness and coverage before changing the app model.

The original checkpoint verified the frozen models. The standalone experiments below trained separate weights. No research route is enabled in the app.

## Update for standalone questions

The [opening-question experiment](../Intelligence/Query/Standalone/README.md) trains on 3,756 opening requests from the Q4 training partition. It uses no chat history at inference. The app parser was also improved for multiple items, vague dates and ambiguous filters. On 743 regression openers it got 650 exactly right, with 26 wrong answers and 58 misses. The refitted standalone model got 685 right, with 22 wrong answers and 36 misses. Q4 with empty history got 690 right, with 23 wrong answers and 30 misses. The candidate remains offline because some sets regressed, especially the 50 Challenge openings.

Run `bash Scripts/query-standalone.sh check` to rebuild the candidate and compare weights and scores. Use `fit` to try changes in `.build/query/standalone`. The app parser contributes features, so reproduce historical Q4 and Q5 results at commit `46caa6f` and the first standalone fit at `986d825`. Preserve these controls. Next, measure fresh independent questions with no prior context. Include missing items, combinations of items, paid versus quoted prices, uncertainty about dates and unsupported requests. Check the displayed filters and receipts on a busy ledger before proposing a rollout.


## Journal interface

Ask now uses an independent read-only call to the Swift parser and spending reader. It supplies no conversation context and saves no new question. The Daybook input bar shows prices, names and quantities before committing a deterministic parse. The model still only proposes drafts. Use the standalone check for the current question goal. Keep the multi-turn tests as historical controls and for compatibility with older storage. The previous 144-message replay tests the historical confirmation path. See the direct-save tests in JournalArchiveTests and the separate journal check on 972 labeled non-purchases for the current entry path.
