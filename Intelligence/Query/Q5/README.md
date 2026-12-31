# Q5 · Conversational correction experiments

Q5 is a local research pipeline. It asks whether an independently trained correction model can improve the frozen Q4 question decoder. A correction changes a question's operation, items or periods. It never edits a payment. The pilot continues to use its existing parser and confirmation flow.

## Results

**Keep the pilot unchanged and retain Q4 as the research baseline.** Q5 scored lower on all three primary metrics. It gave 31 more wrong answers than Q4. None of the twelve datasets met the 98% floor on all three measures for Q5.

| Route | Exact turns | Answer precision | Answer recall | Wrong answers | Missed answers | Perfect chats |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| App | 73.36% | 87.63% | 71.72% | 155 | 329 | 459/743 |
| Q4 | 88.86% | 94.06% | 87.85% | 85 | 122 | 617/743 |
| Q5 | 87.03% | 91.88% | 85.70% | 116 | 125 | 593/743 |

The [report](metrics.md) and [counts](results.tsv) cover ten approaches on 1,858 turns in 743 chats, including 1,531 answerable requests. Relative to Q4, Q5 gained 16 exact turns and lost 50. The paired difference was −1.83 percentage points with a 95% bootstrap interval of −2.89 to −0.81 points, resampling entire chats within each dataset. This interval describes this benchmark mixture. Most conversations are synthetic.

The new [challenge](Challenge.md) was held out until the model was frozen in 6b4cf35. Q5 got 153/200 turns and 21/50 complete conversations right. Q4 got 160 and 25 respectively. The challenge difference alone is inconclusive at −3.5 points with an interval of −8.5 to +1.0. The [human banking diagnostic](human-results.tsv) contains unsupported queries only. Both Q4 and Q5 incorrectly answered one of 100 turns. On the 150 older human-written single questions both reached 141 exact turns.

### What the automated search learned

The revised [leaderboard](ranking.md) compares twelve fits with two controls. The search stopped after two rounds without improvement. The first four fits tied on the selection criterion, as did two later fits. The tie break selected the first perceptron, trained on the 2,211-turn seed. Of these, 1,679 turns had a rankable correct choice, 421 had only one legal choice, and 111 lacked the required choice. The optimizer made seven updates. The selected weights contain 100 nonzero features.

The loop generated 1,024 more distinct conversations with 3,984 turns. The best feedback count rose from 143/160 to 153/160. No later fit beat the seed on the selection criterion. The selected fit gave 20 wrong answers across selection and regression versus 24 for Q4, while exact turns fell from 513 to 510. That small advantage on the weighted cost failed to generalize. The [manifest](training.json) records every run, including per-family errors and allocations. The first development attempt and the revised run together evaluated 28 fits. A separate single-worker run with another Python hash seed reproduced the selected weights, ranking and manifest byte for byte.

### Where the failures come from

The [candidate audit](coverage.md) compares the frozen scorer to the same Q5 machinery without fitted weights. The weights gained six turns and lost one. The net gain of five is small relative to the errors introduced by changes around the scorer.

* **187 of 241 errors** had no correct option after candidate generation and filtering. In 104 cases this was the first error in the conversation. In 83 an error had already occurred. Better ranking alone cannot select a missing frame on those turns.
* **32 errors** had the correct answer available. Q5 declined 15 and picked a wrong answer in 17.
* **22 errors** answered a question requiring clarification. A filter can also disappear in a supported question. Q5 lost a named-item restriction on 12 turns and a date restriction on eight. These counts can overlap. Q4 lost 17 and eight respectively.
* **Item mistakes increased.** When operation and dates were correct, wrong item selections rose from 28 to 59. In c13 Q5 treated a payment method as an item after the restriction was withdrawn. In c34 it interpreted “they” as a new label. In c38 “on my ledger” introduced an item called “ledger” and affected the next two answers.
* **There were real fixes.** Q5 kept dinner as an absent named item in Legacy 16 and honored “yesterday first” in Recovery 36. Yet both Q4 and Q5 answered a count for missing shampoo with an all-items count in c29. A correct SQL calculation can still answer the wrong question.

The SQLite replay used separate database copies, checked totals and receipt membership for the selected query, verified persistence after reopening, and checked that no payment changed. Only the app route uses the production chat router. Research routes propose read-only plans to the same store. These are cloud tests of retrieval and ledger execution. V13 purchase extraction, app UI and iPhone performance are separate checks.

### Next experiment

Keep this loop and change what it optimizes. Start from the stronger Q4 baseline. Train item-span and item-role detection with explicit alternatives for a known item, an absent item, a reference, a payment condition and a genuinely unrestricted request. Require evidence before widening a selection. Preserve clarification when a proposed item cannot be bound safely. Audit the first error in each conversation separately from later failures. Use the current challenge for regression and reserve fresh, independently written conversations for evaluation. Require a candidate to preserve recall and reduce unsafe answers relative to the incumbent before considering rollout.

## Protocol fixed before scoring

* Keep Q4 weights fixed. Fit competing rerankers on training conversations only. Generate new synthetic English examples from a seeded grammar with a fixed budget. Use multiple workers and update the next round's search around the best development settings.
* Split the new development conversations by group within eight failure families. Only aggregate errors from the first half can steer the generator. The second half and Q4 validation rank candidates, each using its own previous predictions. Development measurements are subject to selection bias.
* Include a Q4 control and a control with Q5's proposal and scope checks but no fitted correction weights. Measure exact operation, named items and dates on both sides of a comparison. Penalize a wrong answer more heavily than a missed answer. Keep the strongest candidate across rounds. Stop at the target, a plateau or the budget.
* Exclude normalized evaluation utterances from new training by dropping whole conversations. Use benchmark text only for this exclusion. Freeze code, weights, selection and data fingerprints before opening the new challenge. Run all older benchmarks as regressions. Report the new 50-chat challenge separately. Keep unsupported human banking conversations separate from positive expense queries.
* Run the selected candidate and the earlier routes through SQLite, checking for changes to payments and for answer consistency. Audit repairs and dropped constraints. Promotion requires at least 98% exact accuracy, answer precision and answer recall on each relevant set, no unsafe widening and independent real conversational validation. No automated deployment or user data collection.

Synthetic benchmarks establish reproducibility and expose failure modes. They cannot establish the error rate on real users' conversations.

## Run locally

Use Swift 6, SQLite and zlib headers plus Python 3.12. Training uses the standard library on CPU. The small Q5 weights depend on the frozen Q4 model and the Swift proposal code.

| Command | Purpose |
| --- | --- |
| `bash Scripts/query-improvement.sh fit` | Rebuild training inputs, run tests, train and rank development candidates under `.build/query/q5`. No benchmark inference. |
| `bash Scripts/query-improvement.sh fit --workers 2 --rounds 6 --patience 3 --budget 768 --seed 9001` | Run a separate experiment with different resources and sampling. |
| `bash Scripts/query-improvement.sh validate` | Verify committed model hashes, regenerated data, the leaderboard and the winner's development scores. |
| `bash Scripts/query-improvement.sh compare` | Validate the frozen selection and replay it against all previous routes. |
| `bash Scripts/query-improvement.sh check` | Retrain, verify the fit and replay, then compare the artifacts byte for byte. |

`fit` leaves the repository's selected weights unchanged. To promote a new research run for evaluation, review the refusal, wrong-answer and scope-loss counts. Freeze `weights.json`, `training.json` and `ranking.md` together with the code and data before comparison. Use another unseen challenge for subsequent model selection. The published challenge becomes a regression fixture once its scores are inspected.

### Inside the loop

1. [Data preparation](data.py) holds out complete dialogues. The seed includes 366 Q4 repair conversations and 250 older controls. The 320 [new development turns](Development.md) split evenly into feedback and selection. The Q4 validation set adds 413 regression turns. All benchmark text goes through Unicode normalization for exclusion. This prevents identical turns from entering the new training pool. Paraphrases, common writing patterns and shared templates can remain.
2. [Swift](../CorrectionLab.swift) produces the same legal choices used at inference. A reference frame supplies only the training label and training history. Missing targets count as search failures. Candidate features describe agreement with the advisor, parser, scope, operation, edit proposal and previous state. No item identities, receipt amounts, chat IDs, family labels or expected frames enter the learned features. Q5 stores at most two blocked edits to an unanswered request, separately from answered history.
3. [Four candidates](learning.md) train independently in parallel from cached features. They share no learned parameters with one another. The three single scorers and one specialist model all use Q4 as a fixed advisor. Each new rollout uses its own history. The controls use unmodified Q4 and the first permitted Q5 option respectively.
4. [Ranking](pipeline.py) gives selection and regression equal weight. The loss on each split is `(all errors + wrong answers + dropped-scope turns + answers to unsupported requests) / turns`. A missing answer costs one unit. A wrong answer costs at least two. Rank breaks ties by fewer wrong answers, then more exact turns, then earlier fit. Controls remain visible even if they win. The best trained fit is retained for research.
5. The best fit's **feedback** failures set the next round's budget by family. Each family receives one dialogue, then a share proportional to one plus its error cost. Largest remainders distribute leftover slots. [Generation](generation_notes.md) uses separate seeded streams for the eight families. The selection labels never pick messages for synthesis. Candidate selection can still influence the loop indirectly through which fit supplies feedback.
6. By default there are four rounds including the initial seed fit, four workers and 512 new conversations per additional round. Stop after two consecutive rounds without improvement, at the budget, or after reaching the 98% development floor without a dropped filter or an answer to an unsupported query. This is a bounded search. A plateau may indicate that the correct scope was never proposed, which more training alone cannot fix.

### Development history

The [initial run](first-ranking.md) at commit 4285914 ranked the unmodified Q4 control first. Feedback and Q4 development errors exposed qualifiers misread as new items, cancellation carrying a stale restriction and edits that changed both comparison sides. We revised proposal generation and ran the same selection protocol again before benchmarking. The selection set was reused for ranking, so only the new challenge measures generalization to previously unscored conversations.
