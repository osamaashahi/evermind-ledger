# Q2 verification experiment

## Evaluation protocol

Compare the shipped parser, standalone Q1, the Q1 hybrid and Q2 on all seven previous query sets plus an independent set of 60 three-turn conversations. The seven previous sets are regressions. Leave the independent wording and labels out of model design. Use only normalized text for duplicate detection and file hashes for provenance. All dialogues are synthetic. No user data, model downloads or third-party packages enter the experiment.

Freeze the verifier and its thresholds before replay. Keep the current app and Q1 weights fixed at 82df92f. Train from the mistakes of Q1 copies fitted on other conversations and a separate set of previously unseen training questions. When a prediction is wrong, let its effects propagate to follow-ups. Use only training-side validation conversations to make decisions about the verifier.

Every variant receives an independent SQLite chat with the same purchases. The current parser uses the real send path. The learned variants operate on questions only and must pass the same accounting, evidence, restart and no-write checks as Q1. No changes to purchase detection, confirmation or the shipping app.

Aim for at least 98% exact turns, answer precision and recall on each dataset. Also report incorrect answers, appropriate clarifications, missed answers, follow-ups and fully correct conversations. A wrong calculation, item, period or comparison operand counts as an error even when the total happens to match. Compare each alternative against the Q1 hybrid on the same dialogues and report uncertainty by resampling whole dialogues. Keep historical, validation and independent results separate.

## How Q2 works

The verifier uses two regularized logistic regressions written in Swift. The first estimates whether the available fields can answer the question. Its inputs include the words remaining after replacing item names and dates, references to previous answers, agreement between the parser and Q1, and evidence for constraints such as payment method, transaction size and grouping. The second checks whether each proposed calculation matches the request. It scores the operation, item and date selections, both comparison operands, the role of prior answers, and the proposal's rank and source. Both models use deterministic full-batch Adam for 240 iterations with weights rounded to five decimal places.

Candidate generation keeps the original parser and Q1 hybrid suggestions and up to five executable Q1 interpretations. The candidate verifier runs on supported questions only. An explicit command follows the command parser. Unresolved numeric constraints and references with no antecedent trigger clarification. The verifier preserves explicitly coordinated missing labels so a known item cannot silently stand in for the whole request. English cue lists and guardrails remain part of the design. Learned scores do not have a calibrated probability interpretation.

The verifier never supplies an amount, selects a receipt by ID, or writes an expense. The test harness passes a structured query to the same SQLite answer code the app uses. During replay each variant sees only its own prior predictions. The harness verifies contributing purchases, dates, amounts, comparison differences, outstanding work and frozen answers after reopening the database.

## Training data

- For 2,816 turns in the original Q1 training data, fit five copies of Q1. Keep entire conversations with the same normalized opening together. Exclude any other training conversation containing a matching turn from that fold's fit. Every original conversation is a prediction target exactly once.
- Run the frozen Q1 model on another 1,762 synthetic training turns it never saw. They include 258 separately AI-authored turns, 714 generated turns contrasting similar supported and unsupported questions, and 790 turns about group, owner and period references. The last group was added after inspecting validation errors.
- Replay both hybrid and standalone histories when they differ, splitting the example weight between them. Use gold labels only to mark answerability and exact candidate matches. The 4,578 training turns yielded 4,966 answerability samples and 19,620 candidate samples. The hybrid made 674 incorrect proposals and missed 168 answerable turns on this purposely difficult training mix.
- The 316 validation turns belong to 121 other conversations. They influenced the feature design, generation and decision thresholds. They measure development progress only. The [manifest](split.json) records hashes and sizes. Training and validation exclude complete dialogues with a normalized utterance in any scored test set.

## Frozen selection

Q2 reached 314/316 exact validation turns, including 69/69 required clarifications and 245/247 correct answers. The two remaining requests were deferred. The support logit must be at least 0.5 when there is evidence of a constraint and 0 otherwise. The best candidate logit must exceed −1.5. Both thresholds and all weights are fixed before benchmark replay. A second fit produced identical bytes. The SHA-256 of the verifier is 467388e3a154d0e546d9b11b69db931b30e08dc79bceaa03cc07df65eb45e547.
