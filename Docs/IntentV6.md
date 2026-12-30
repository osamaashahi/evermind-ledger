# Evermind Intelligence V6

## Protocol before training

Aim for at least 98% precision, recall, binary accuracy and top intent accuracy, with 99% as the stretch goal. Treat each target separately. A purchase sent to review is still missed for the original routing metric. Scores never authorize a ledger entry. Keep this experiment outside the app, in English, with local training and no external packages or currency-specific conditions.

The V5 specialist suppressed valid purchases while blocking errors. V6 will separate three questions about the same message.

1. Did the speaker report an actual personal expense? Count clear shorthand and explicit payments even when the item or amount is missing. Exclude queries, edits, other payers, plans, refunds, quotes and unrelated events. An unresolved report with no evidence of a completed expense is negative.
2. Which of the ten existing intents best describes the request? Keep the historical annotation policy including the clarify class. Score purchase referrals and top labels on the same data as V5.
3. Is there enough evidence to propose a simple expense for verification? Require an identified item or basket and one explicit numeric total. Prices in words, mixed actions, unresolved payers, shared payments, multiple amounts and missing details need review. This is a label for eligibility to verify. Correct span extraction, final accounting and ledger safety are separate tests.

Use only previous training rows and new fictional English training messages for fitting. Use earlier development and separately written development data for model selection. Separate writers prepare a new blind sample before selection. Screen new data for overlap against all earlier splits, including numeric and punctuation variants. Report source limitations. These new messages are written by AI, with no evidence of reliability on people's own messages.

Compare locally trained feature models and blends with prior models. Select on development only. Minimize the largest deficit to 98% among purchase precision, recall, routing accuracy and ten-way accuracy, then prefer the smaller total deficit and higher recall. Balance development sets equally. Independently choose the event and readiness decisions using the new multi-label development set, with the same objective on their respective precision, recall and accuracy. Include missed readiness due to upstream decisions. Keep the original task and new tasks separate. No optimizing against historical tests, their prior decisions or the blind sample.

Freeze the models and cutoffs in Git before scoring the evaluation data. Compare V1 through V6, the original independent model and its V5 retrain at their frozen settings across every previous group, subset and development set. Report historical and new blind performance separately, paired changes against V5 and V4B, and what each part adds. Keep any regressions. The only fresh test is the new blind set. A claim that all targets are met requires all comparable measures to reach the threshold on each mixed benchmark, including the blind set.

### Additional check before opening V6 results

The old benchmark only labels the original task. Give two isolated AI reviewers the shuffled text of the 144 Mac fixtures and three earlier blind samples (1,277 messages). Withhold the source names, original labels, all predictions and new test. Each reviewer independently labels expense occurrence and eligibility for verification. Keep both ratings and report performance against each reviewer, counting every disagreement. Measure agreement as a check on the definitions. Neither review can affect training, model choice or the primary blind test.

## Follow-up protocol after opening V6

The original blind results showed 96 of 104 eligible expenses and 16 false eligibility decisions. Try one separate V6B study of verification eligibility. The 437 examples are now known and cannot be used for model choice. Keep V6, its event and intent decisions, the numerical condition and all previous scores unchanged. Add one conditional model for whether the stated amount and item are sufficient. Train on earlier eligible training inputs and new fictional contrast pairs about uncertainty, shares, referents and multiple actions. Never train on past tests or use their predictions to choose the blend.

Reserve another blind writing task before scoring the follow-up. Reuse the 344 development cases for selection. Require at least 87 eligible transactions recovered, then minimize false eligibility decisions, then maximize recall. Also report a comparison on the new sample at the original V6 settings. Compare the original and revised readiness measures against both earlier reviewers as well. Changes on previously opened examples are diagnostic. Only the new test can measure this follow-up on unseen language. This is the last model selection round in this study.

### Decision before the V6B blind test

The incumbent won on development, finding 87 of 93 eligible expenses with five false positives. **Retain V6.** Report the highest ranked nonzero specialist (25% specialist, 75% V6, cutoff 0.41) separately as the V6B challenger. It recovered one additional eligible expense but introduced one additional false positive on development. Store this rejected candidate for the comparison only. No choice will be made on the new test.
