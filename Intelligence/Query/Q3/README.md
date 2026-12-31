# Q3 joint query experiment

## Protocol before training

Build one model that selects a verified spending calculation or clarification. Expand item sets, time windows, comparison edits and references beyond the five alternatives in Q2. Keep all model experiments outside the app. The ledger remains solely responsible for arithmetic and evidence.

Replay five approaches on identical SQLite ledgers. Compare the app at 3b86471, Q1 alone, the Q1 hybrid, Q2 and Q3. Keep all eight earlier sets as regressions. Reserve 60 new three-turn English conversations with a different ledger vocabulary, and all 150 crowd-written CLINC150 spending_history requests as a separate single-turn evaluation. Evermind annotations for the public data are new. This is a constrained test of the question engine, without a general chat router. Report the human questions separately, including unsupported requests and any overlap with previous work.

Exclude entire training dialogues on normalized evaluation text overlap. Select weights and policy using only training-side validation, and freeze them on GitHub before benchmark scoring. Never provide correct previous answers at evaluation time. Score both operands in order, including dates and every item. Require an actual clarification for unsupported questions. Verify historical evidence and no changes to payments, even if a question was misunderstood.

Aim for at least 98% exact turns, answer precision and answer recall on each set. Report the number of correct answers, misses, unsupported requests answered, wrong calculations, incorrect selections, complete chats and follow-ups. Audit whether the correct option was generated under each model's own history. Compare Q3 against Q2 by resampling whole conversations. Do not infer real-world performance from the pooled fixtures.

## Frozen approach

The standalone scorer struggled on familiar follow-ups in validation. The selected Q3 route uses the new scorer together with the frozen Q1 and Q2 weights. The standalone scorer and the combined policy are evaluated separately on validation, each with its own predicted chat history. The five-way SQLite benchmark uses the combined policy for Q3.

- **Search.** Generate the supported operations, item sets, calendar periods and ordered comparisons, plus clarification. Q3 scores the expanded set without a top-five cutoff. It can revise just one operand, reuse a previous group, split an ordered pair back into two selections and compare an item with overall spending. Store mention order separately from the sorted matching identities. An intervening clarification clears both previous selections and order.
- **Learning.** The model scores whole queries using lexical and structural features, evidence from the existing parser and shared factors for operations, time, items and comparison edits. Optimize weighted log likelihood of the correct query plus 0.65 times the log probability assigned to the correct action. The answer action sums over all executable queries. Each of 16 AdaGrad epochs uses a deterministic shuffle. Average the last eight epochs. Printed epoch loss is the unweighted full-query loss only.
- **Decision.** Keep explicit commands, protect missing labels, and check for unsupported constraints such as payment method, vague time and ungrounded comparisons. Currency name checks use Foundation data. Favor explicitly aligned selections when narrowing a group or changing one operand. When unconstrained scores disagree, Q3 can choose an answer outside Q2's shortlist or override it by more than four score units. The numbers are model scores, without probability calibration. See [JointQuery.swift](../JointQuery.swift) and [JointPolicy.swift](../JointPolicy.swift) for the full policy and exceptions.
- **Scope.** No network, third-party libraries, customer records, amount generation or app model changes. The experimental routes receive a question in isolation from the payment-entry router. The app route uses the normal chat entry point. A correct calculation for the wrong question counts as an error.

## Training and validation

[Split hashes](split.json) cover 8,531 training turns in 3,390 conversations, including 5,411 distinct normalized messages. The sources are 4,578 earlier training turns, 240 additional AI-authored turns and 3,713 generated turns. Seven targets were unavailable during candidate generation and excluded from gradient updates. The remaining 8,524 examples were used to fit 4,501 features and 68 factors. Only fitting uses the previous expected interpretation.

The development split keeps 316 Q2 validation turns and adds 55 AI-authored turns. It contains 296 answerable questions and 75 requiring clarification. Model and policy decisions used this split repeatedly. Its scores measure tuning progress. Neither new test set shares a normalized message with the earlier query training, tuning or evaluation material. The [public source and annotation notes](APublic.md) describe exposure in a separate intent task.

On [validation](validation.tsv), Q2 scored 342/371, the raw joint scorer 340/371 and the combined Q3 policy 368/371. Q3 answered all 296 supported requests, with 293 correct, and correctly clarified 75/75. Its three errors were a wrong operation, a wrong comparison edit and a total interpreted as a comparison. The last two validation columns use Q2 as the baseline. In the benchmark tables the baseline for those columns is the app.
