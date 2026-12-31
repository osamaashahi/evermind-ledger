# Q2 verification experiment

## Evaluation protocol

Compare the shipped parser, standalone Q1, the Q1 hybrid and Q2 on all seven previous query sets plus an independent set of 60 three-turn conversations. The seven previous sets are regressions. Leave the independent wording and labels out of model design. Use only normalized text for duplicate detection and file hashes for provenance. All dialogues are synthetic. No user data, model downloads or third-party packages enter the experiment.

Freeze the verifier and its thresholds before replay. Keep the current app and Q1 weights fixed at 82df92f. Train from the mistakes of Q1 copies fitted on other conversations and a separate set of previously unseen training questions. When a prediction is wrong, let its effects propagate to follow-ups. Use only training-side validation conversations to make decisions about the verifier.

Every variant receives an independent SQLite chat with the same purchases. The current parser uses the real send path. The learned variants operate on questions only and must pass the same accounting, evidence, restart and no-write checks as Q1. No changes to purchase detection, confirmation or the shipping app.

Aim for at least 98% exact turns, answer precision and recall on each dataset. Also report incorrect answers, appropriate clarifications, missed answers, follow-ups and fully correct conversations. A wrong calculation, item, period or comparison operand counts as an error even when the total happens to match. Compare each alternative against the Q1 hybrid on the same dialogues and report uncertainty by resampling whole dialogues. Keep historical, validation and independent results separate.
