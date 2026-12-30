# Q1 conversational query experiment

[Results](#results) · [Reproduce locally](#reproduce-locally)

## Protocol fixed before training

The reference is the Swift chat pipeline at 2aa4a57. The challenger will predict a structured spending question from a single English message, ledger item names, the capture day and prior predicted queries in the same conversation. Compare an in-house learned decoder and a hybrid with the shipped parser. Keep the experiment separate from the app until independently validated. Only SQLite can supply money and evidence.

Use separate synthetic training dialogues. Remove training dialogues that overlap an evaluation utterance after case and punctuation normalization. No evaluation labels enter training. Group the training-only validation split by dialogue. Select the configuration before scoring the independent sets. Replay every conversation from scratch, without feeding correct answers to the next turn. Check dates, item sets, operation and both sides of comparisons together. Measure answered precision, answer recall, clarification, initial turns, follow-ups and whole dialogues. Report incorrect answers separately from abstentions. Verify that neither route changes spending.

| Set | Turns | Role |
| --- | ---: | --- |
| Development | 249 | Existing regression |
| Holdout | 160 | Existing regression |
| Fresh | 120 | Existing regression |
| Unfamiliar | 100 | Existing regression with different items |
| Locked | 120 | Previous independent test, already measured |
| Blind | 180 | New independently authored synthetic test with 15 different labels |
| Legacy | 19 | Questions from the original expense evaluation |

Target 98–99% exact turns, precision and recall. The four older regression sets influenced the shipped grammar, so report them separately from the new test. All data are synthetic, including the independently AI-authored blind set. The new set has 60 three-turn dialogues and 21 requests requiring clarification. Its SHA-256 is a7848b093ab8002800d87bed510d5d01d7e2b12e4cfa953fb75b049aaf0d60df.

## Frozen Q1

The final training split contains 2,816 turns in 1,225 dialogues, with 1,800 distinct normalized messages. Sources include 350 AI-authored turns, 1,600 generated turns and 1,216 contrastive turns before exclusions. The 76 validation turns in 11 separate dialogues were used to refine features, training coverage and candidate constraints. The parser got 41 right on validation, Q1 got 74 and the hybrid got 76. These numbers measure tuning progress only.

Q1 uses the ledger's label spellings and calendar to identify item and date mentions. It enumerates legal selections, including edits to the previous two queries, two-sided comparisons and clarification. A conditional log-linear model jointly scores each candidate using shared operation, item, period and context factors. The Swift trainer uses a fixed shuffle, 18 passes of AdaGrad, higher weight for authored examples and averaging over the last nine passes. All 2,816 training targets were reachable. No third-party packages or network calls are needed.

The standalone model uses no parser prediction. The hybrid preserves explicit commands, checks unsupported constraints, generally trusts executable parser results and can recover a scope or a missed question. It requires a score gap of at least 0.5 for fallback from an unresolved question. This gap is a ranking heuristic, not a calibrated probability. Selection and thresholds are frozen before benchmark scoring. Weight file SHA-256 is ded40d177f871b4341097a06f4876c79edf216e9a07aeeb53b898b5fe7c73e38.

Legacy includes explicit commands and requests for items absent from the ledger.

## Results

**Keep the shipped parser for now.** Q1 learned to resolve many unfamiliar follow-ups. The hybrid had the best total score across these fixtures, but answered eight unsupported requests and selected the wrong items on six more turns. Either can give a convincing, incorrect financial answer. No route reached 98–99% exact turns, precision and recall on every set.

The comparison covers 948 turns in 373 synthetic chats. Each route got a separate copy of the same SQLite ledger for each conversation. The current route used the real send path with suggestions enabled. Q1 and the hybrid received questions directly. They used the app's existing answer storage and calculation path, without running a purchase detector first. This measures question understanding. It does not measure whether a model can safely tell an expense entry from a question in mixed chat.

All 2,844 replays preserved the original purchases. None created a draft, suggestion, edit or pending payment. For each executed query the evaluator independently selected the receipt revisions, verified the amounts, missing items and unfinished work, and checked both sides of any comparison. It reopened each chat and compared its saved reports. These checks succeeded even when a route misunderstood the question.

**Reading the table**

- Exact turns require the right operation, item sets and date boundaries for both operands, or a required clarification. A general review screen never counts as a clarification.
- Precision divides correct answers by all answers given. Recall divides them by questions that could be answered. An answered question with the wrong scope counts against both. A correctly requested clarification contributes to exact turns only.
- Wrong counts executed incorrect answers. A perfect dialogue requires every turn to be exact. Wins and losses count turns corrected and newly broken relative to the current route, including the effects of earlier turns.
- The [raw counts](results.tsv) include operations, items, dates, opening turns, missed answers and clarifications. Each dataset is scored separately. The [validation file](validation.tsv) covers tuning only.

| Set | Route | Exact | Precision | Recall | Wrong | Follow-ups | Perfect dialogues | Wins / losses |
| --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Development | current | 249/249 (100.0%) | 100.0% | 100.0% | 0 | 185/185 | 64/64 | 0 / 0 |
| Development | learned | 223/249 (89.6%) | 91.8% | 90.6% | 18 | 164/185 | 43/64 | 0 / 26 |
| Development | hybrid | 246/249 (98.8%) | 99.5% | 99.1% | 1 | 182/185 | 62/64 | 0 / 3 |
| Holdout | current | 156/160 (97.5%) | 100.0% | 97.2% | 0 | 78/80 | 78/80 | 0 / 0 |
| Holdout | learned | 152/160 (95.0%) | 95.8% | 95.8% | 6 | 77/80 | 73/80 | 4 / 8 |
| Holdout | hybrid | 154/160 (96.2%) | 98.6% | 97.2% | 2 | 78/80 | 76/80 | 0 / 2 |
| Fresh | current | 120/120 (100.0%) | 100.0% | 100.0% | 0 | 80/80 | 40/40 | 0 / 0 |
| Fresh | learned | 111/120 (92.5%) | 94.4% | 93.5% | 6 | 73/80 | 32/40 | 0 / 9 |
| Fresh | hybrid | 118/120 (98.3%) | 98.2% | 100.0% | 2 | 78/80 | 38/40 | 0 / 2 |
| Unfamiliar | current | 96/100 (96.0%) | 100.0% | 95.6% | 0 | 48/50 | 48/50 | 0 / 0 |
| Unfamiliar | learned | 92/100 (92.0%) | 91.2% | 92.2% | 8 | 47/50 | 43/50 | 4 / 8 |
| Unfamiliar | hybrid | 100/100 (100.0%) | 100.0% | 100.0% | 0 | 50/50 | 50/50 | 4 / 0 |
| Legacy | current | 19/19 (100.0%) | 100.0% | 100.0% | 0 | — | 19/19 | 0 / 0 |
| Legacy | learned | 12/19 (63.2%) | 64.3% | 56.2% | 5 | — | 12/19 | 0 / 7 |
| Legacy | hybrid | 19/19 (100.0%) | 100.0% | 100.0% | 0 | — | 19/19 | 0 / 0 |
| Locked | current | 86/120 (71.7%) | 84.3% | 70.1% | 14 | 39/60 | 36/60 | 0 / 0 |
| Locked | learned | 109/120 (90.8%) | 93.2% | 89.7% | 7 | 56/60 | 51/60 | 29 / 6 |
| Locked | hybrid | 113/120 (94.2%) | 96.2% | 94.4% | 4 | 55/60 | 55/60 | 27 / 0 |
| Blind | current | 152/180 (84.4%) | 89.8% | 83.0% | 15 | 100/120 | 42/60 | 0 / 0 |
| Blind | learned | 176/180 (97.8%) | 98.1% | 98.1% | 3 | 116/120 | 56/60 | 27 / 3 |
| Blind | hybrid | 175/180 (97.2%) | 96.9% | 98.1% | 5 | 115/120 | 55/60 | 24 / 1 |

### What changed

- **Blind.** Q1 raised exact turns by 13.3 percentage points. All 60 openings were correct. It got 116 of 120 follow-ups right. It reversed first and latest once, used a wrong date range once, counted an unsupported request and asked once for clarification on a supported total. Seven messages repeated wording from older tests after normalization. On the other 173, scores were 145 for the parser, 169 for Q1 and 168 for the hybrid. History still included all prior turns.
- **Locked.** The hybrid recovered 27 turns without losing any previously correct turns. It answered 101 of 107 answerable questions correctly. It missed three, chose incorrect items on three and answered one unsupported question. Whole conversations were correct in 55 of 60 cases, up from 36.
- **Earlier regression sets.** The parser scored 621/629 with zero wrong answers. The hybrid reached 618/629. It recovered four turns but lost seven, including five unsupported requests it turned into totals. Q1 alone scored 578/629. In particular, a dictionary derived from the ledger alone cannot name an item that has never been purchased. Explicit commands and questions about absent items need separate handling.
- **All seven fixtures.** The hybrid scored 925/948 (97.57%), with 832/846 answer precision (98.35%) and 832/847 answer recall (98.23%). The parser scored 878/948 (92.62%), with 780/809 precision (96.42%) and 780/847 recall (92.09%). Q1 alone scored 875/948 (92.30%), with 785/838 precision (93.68%) and 785/847 recall (92.68%). These totals describe this mix of fixtures. They cannot estimate real user accuracy.

A paired bootstrap sampled whole dialogues with replacement 10,000 times. The estimated 95% intervals for exact-turn gains over the parser on Blind were +6.7 to +20.6 percentage points for Q1 and +6.7 to +19.4 for the hybrid. On Locked they were +9.2 to +30.0 and +14.2 to +31.7. These intervals describe variability within the synthetic tasks. They do not capture the shift to real user language.

### Next decision

Keep Q1 out of the iPhone target. An independent check should verify that every requested constraint can be represented by the ledger before permitting a fallback answer. Require particular care when the two routes disagree on item scope, when a qualifier has no supporting field, or when the requested item is missing. Train that decision on out-of-fold model mistakes from training dialogues. Evaluate on fresh, consented English conversations that mix expenses, questions and corrections, with separate counts for incorrect answers, lost recall and entire conversations. Retain the seven scored sets as regression tests.

## Reproduce locally

Run `bash Scripts/check-query-model.sh` from the repository root. The cloud run used Swift 6.2.4, system SQLite and zlib, and Python 3.12. It checks the data manifest, refits weights under `.build/query`, compares them byte for byte, replays validation and all seven benchmarks, verifies the saved counts and prints the table with paired intervals. The model, dataset hashes and selection logic were committed at `ebe6fca` before the benchmark run.

For a replay without training, run `bash Scripts/query-model.sh compare` followed by `python3 -BS Intelligence/Query/report.py`. The per-turn diagnostic file under `.build/query` contains operation labels and match flags. The app records no analytics for this experiment.
