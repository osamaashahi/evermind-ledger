# Q4 conversational recovery

## Protocol before training

Keep this experiment outside the app. Measure whether a query can be repaired without treating an unanswered request as a confirmed result or allowing an old answer to leak into a different chat. Store a bounded description of one pending question. A missing date can be supplied by the next turn. An unsupported filter needs to be removed explicitly. Clear pending context on abandonment, a new topic, another failed repair, or a chat switch. No raw message, payment amount or user identity belongs in pending state.

Fit a new structured model using separate English training dialogues. Retain full ordered comparisons, extend item and time choices and test Q3's standalone scorer with and without its unsupported-request checks. Select the Q4 policy on training-side validation. Keep the ten previous datasets as regressions. Freeze new multi-turn fixtures and the selected model before benchmark replay. Remove entire training dialogues that share normalized wording with a test or validation case. Document prior exposure separately.

Compare the app, Q1 alone and hybrid, Q2, Q3, the standalone Q3 baselines and Q4 on identical seeded SQLite ledgers. Replay Q4 without pending memory for attribution. Each approach builds its own history from predictions. Verify returned receipts, arithmetic, historical snapshots and absence of payment changes. A correct calculation on a wrong query is an error. Score both comparison operands in order. A review screen is insufficient for a required clarification.

Report exact turns, answer precision and recall, wrong answers, deferrals, follow-ups, entire correct chats, and recovery after required clarification. Diagnose missing candidates and changed decisions. Estimate paired uncertainty by resampling whole chats. The goal is at least 98% on each of the three main metrics on every dataset. Keep public single-turn, human conversation and synthetic evidence separate. Only call a source human-written if authorship is documented, and disclose any simulation, labeling and domain limits.
