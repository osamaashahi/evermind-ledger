# Q4 conversational recovery

## Protocol before training

Keep this experiment outside the app. Measure whether a query can be repaired without treating an unanswered request as a confirmed result or allowing an old answer to leak into a different chat. Store a bounded description of one pending question. A missing date can be supplied by the next turn. An unsupported filter needs to be removed explicitly. Clear pending context on abandonment, a new topic, another failed repair, or a chat switch. No raw message, payment amount or user identity belongs in pending state.

Fit a new structured model using separate English training dialogues. Retain full ordered comparisons, extend item and time choices and test Q3's standalone scorer with and without its unsupported-request checks. Select the Q4 policy on training-side validation. Keep the ten previous datasets as regressions. Freeze new multi-turn fixtures and the selected model before benchmark replay. Remove entire training dialogues that share normalized wording with a test or validation case. Document prior exposure separately.

Compare the app, Q1 alone and hybrid, Q2, Q3, the standalone Q3 baselines and Q4 on identical seeded SQLite ledgers. Replay Q4 without pending memory for attribution. Each approach builds its own history from predictions. Verify returned receipts, arithmetic, historical snapshots and absence of payment changes. A correct calculation on a wrong query is an error. Score both comparison operands in order. A review screen is insufficient for a required clarification.

Report exact turns, answer precision and recall, wrong answers, deferrals, follow-ups, entire correct chats, and recovery after required clarification. Diagnose missing candidates and changed decisions. Estimate paired uncertainty by resampling whole chats. The goal is at least 98% on each of the three main metrics on every dataset. Keep public single-turn, human conversation and synthetic evidence separate. Only call a source human-written if authorship is documented, and disclose any simulation, labeling and domain limits.

## Design

[QuestionMemory](../QuestionMemory.swift) holds up to two completed selections and a separate one-turn description of an unanswered question. The latter stores only ledger identities, calendar boundaries, operation cues and types of missing information. It cannot query the ledger. A successful repair becomes the first completed answer in a new chain. A second unsuccessful attempt expires the pending description. Chat switches, commands, cancellation and fresh topics have separate reset checks. The research process keeps this state in memory. No state was added to the production database or iOS app.

[RepairSpace](../RepairSpace.swift) generates alternatives for a missing item, a named group, a calendar change, one side of a comparison and an explicit all-items reset. It can consider an incomplete prior request when generating candidates for the next message. It never treats an unresolved hypothesis as a historical receipt. [RepairPolicy](../RepairPolicy.swift) checks for unsupported requests and competing restrictions. Known item spellings come from the ledger. Currency names and codes come from Foundation. The policy includes English language rules and structural constraints. The decision to use the prior scope, the selected operation and the choice of receipt filters can still be wrong.

The new model scores complete selections and clarification jointly. A separate feature indicates agreement with the apparent operation. Other features describe amendments and which missing slots the new message supplies. The objective adds 0.65 times the log probability of the correct answer-or-clarify action to the full-query log likelihood. Training uses 16 deterministic AdaGrad passes and averages the last eight. Fitting uses previous training targets. Validation and evaluation use each route's previous predictions. The Q4 route uses its own weights and standard-library code without a Q2 or Q3 fallback. The no-memory control uses the same Q4 weights, policy, confirmed history and feature code with retention of pending questions disabled.

## Model selection

The single fit varied as the features and policy changed. For the final model we averaged three matrices from identical training examples shuffled with seeds 9301, 7289 and 5617. They share the same 5,064 input features and 88 output factors. Each fit used 9,815 turns. Four expected selections never appeared in the available candidates and were skipped in gradient updates. Inference scores one matrix. No evaluation answers are supplied during fitting or replay.

On [validation](validation.tsv), the selected policy scored 409/413, with 321 correct financial answers, two wrong, two deferred and all 88 required clarifications correct. Disabling pending memory scored 398/413. The corrected single fit before the final policy and averaging changes scored 404/413. Model selection used these validation results, so they are not independent performance estimates.

## Data and limitations

The [split manifest](split.json) records 9,819 training turns in 3,756 dialogues, with 6,480 distinct normalized messages. The sources are 8,531 Q3 training turns, 114 additional AI-written turns and 1,174 additional generated turns. The 413 validation turns include 42 new ones. These are synthetic dialogues. We used validation repeatedly during development. Neither new benchmark shares normalized wording with query training or validation.

- [Recovery](Recovery.md) contains 50 new four-turn synthetic conversations from a separate AI author. Three turns share wording with earlier evaluations. We report all 200 and a sensitivity analysis on the other 197 with the same predicted histories. The 38 repair pairs were fixed before scoring.
- [MultiDoGO](Human.md) contains 50 pairs of human-written banking requests. The original agent responses are omitted. This is a separate, in-memory check for inappropriate answers on unsupported requests. The app control is its query parser. Authors worked from scenarios. No one in these pairs was asking a supported expense question under the test labels. We knew the domain and designed unsupported banking checks before evaluation. These results cannot establish recall or successful repairs for human spending dialogues.
- [CLINC150](../Q3/APublic.md) is part of the ten earlier regression sets. Those 150 questions have human-authored wording and AI-reviewed ledger labels. They contain no linked follow-ups. The earlier intent project used 92 in training and 29 in testing.

## Reproduce locally

Run from the repository root with Swift 6, SQLite, zlib and Python 3.12. The scripts use the local toolchain and checked-in assets.

    bash Scripts/query-recovery.sh check

The check verifies data manifests and the licensed extract, retrains the model, checks weights and validation, replays the eleven datasets and verifies the resulting reports. It checks the 50 previous SQLite rows byte for byte and the two standalone Q3 controls on their common columns. The final two columns in the raw results count wins and losses relative to the app. The Q3 exploratory study used Q2 as its reference for those columns. The bank diagnostic stays outside these totals.

Use fit mode to refit and run a SQLite smoke test using earlier validation chats only. The validate and compare modes use the checked-in model. QUERY_DETAILS=1 enables fit and validation diagnostics. The comparison requires fresh independent databases per dialogue and approach. The app uses its regular send path. The other routes receive a question directly and call the ledger's existing historical answer code. No model can create a payment in the experimental routes. This evaluation does not test real-world routing between expense entry and questions.
