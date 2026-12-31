# Q5 · Conversational correction experiments

Q5 is a local research pipeline. It asks whether an independently trained correction model can improve the frozen Q4 question decoder. A correction changes a question's operation, items or periods. It never edits a payment. The pilot continues to use its existing parser and confirmation flow.

## Protocol fixed before scoring

* Keep Q4 weights fixed. Fit competing rerankers on training conversations only. Generate new synthetic English examples from a seeded grammar with a fixed budget. Use multiple workers and update the next round's search around the best development settings.
* Split the new development conversations by group within eight failure families. Only aggregate errors from the first half can steer the generator. The second half and Q4 validation rank candidates, each using its own previous predictions. Development measurements are subject to selection bias.
* Include a Q4 control and a control with Q5's proposal and scope checks but no fitted correction weights. Measure exact operation, named items and dates on both sides of a comparison. Penalize a wrong answer more heavily than a missed answer. Keep the strongest candidate across rounds. Stop at the target, a plateau or the budget.
* Exclude normalized evaluation utterances from new training by dropping whole conversations. Use benchmark text only for this exclusion. Freeze code, weights, selection and data fingerprints before opening the new challenge. Run all older benchmarks as regressions. Report the new 50-chat challenge separately. Keep unsupported human banking conversations separate from positive expense queries.
* Run the selected candidate and the earlier routes through SQLite, checking for changes to payments and for answer consistency. Audit repairs and dropped constraints. Promotion requires at least 98% exact accuracy, answer precision and answer recall on each relevant set, no unsafe widening and independent real conversational validation. No automated deployment or user data collection.

Synthetic benchmarks establish reproducibility and expose failure modes. They cannot establish the error rate on real users' conversations.
