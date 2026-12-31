# Q2 verification experiment

## Results

**Keep Q2 in research.** It improved precision across these fixtures, but missed the 98–99% target and did not improve overall answer recall. The app still uses its existing query parser. The Q2 model, thresholds and guardrails were frozen in c05f52b. See the [eight-dataset comparison](metrics.md) and [raw counts](results.tsv).

| Route | Exact turns | Answer precision | Answer recall | Wrong answers | Entire dialogues correct |
| --- | ---: | ---: | ---: | ---: | ---: |
| App | 991/1,128 (87.85%) | 94.48% | 87.04% | 51 | 350/433 |
| Q1 alone | 1,036/1,128 (91.84%) | 93.28% | 92.72% | 67 | 356/433 |
| Q1 hybrid | 1,078/1,128 (95.57%) | 96.70% | 96.51% | 33 | 397/433 |
| Q2 | 1,084/1,128 (96.10%) | 97.28% | 96.41% | 27 | 400/433 |

Exact turns include required clarifications. Answer precision counts correct financial answers divided by all answers given. Answer recall divides those correct answers by 1,003 answerable requests. A wrong scope hurts both metrics. A review screen does not count as a correct clarification. There was one unsupported turn where the app gave neither an answer nor an explicit clarification. In the raw counts, wins and losses use the app as the reference. The paired table in the report uses the Q1 hybrid.

- **All eight sets.** Compared with the Q1 hybrid, Q2 correctly clarified seven more unsupported requests (117 vs 110 of 125) and gave one fewer correct financial answer (967 vs 968). Wrong answers fell from 33 to 27. Both missed 17 supported questions. Q2 handled 665/695 follow-ups correctly, up from 655. It answered eight unsupported questions, chose a wrong operation five times and chose wrong items or dates 14 times.
- **Seven earlier sets.** Q2 and the hybrid both scored 925/948. Q2 gained 17 turns and lost 17. It reached 100% on Holdout, Fresh and Legacy and 98.9% on Blind. It lost ground on Development, Unfamiliar and Locked. These results are regression measurements.
- **New independent set.** Q2 scored 159/180 against 153 for the hybrid, 161 for Q1 alone and 113 for the app. It handled 103/120 follow-ups and 46/60 entire chats correctly. Q2 and Q1 alone both gave 14 wrong answers. Q2 correctly declined three more unsupported requests but answered five fewer supported ones. Two messages shared wording with old tests. Removing those messages from scoring while retaining their history leaves Q2 at 158/178. No message duplicated Q1 training text.
- **Uncertainty.** On the new set Q2 gained ten turns and lost four against the hybrid. The 95% paired bootstrap interval for the difference was −1.1 to +8.3 percentage points, resampling 60 whole dialogues 10,000 times. A gain of this size is inconclusive. The data are synthetic, with no estimate of performance on real users or routing in mixed chat.

## Where answers were lost

The [post-replay analysis](coverage.tsv) reconstructed Q2's own history and verified each prediction against the saved evaluation flags before checking the expected query. Of 36 supported questions Q2 missed or answered incorrectly, the correct option was absent nine times, declined 12 times and available but outranked 15 times.

On the independent set, six of 156 supported requests lacked the right option. Another four had a valid option but received clarification, and six received the wrong option. With these histories fixed, even selecting every available correct option gives only 150/156 (96.2%) recall. Earlier corrections could change later options. This diagnostic measures one pass, without supplying correct history.

The next experiment should expand the item and date choices for follow-ups and test them on new conversations. Measure how often the right option exists before adjusting the decision thresholds. Collect a consented human-written test set with explicit intended scopes before making a release decision. Avoid using these eight sets to tune a new model and then presenting them as independent evidence.

## Evaluation protocol

Compare the shipped parser, standalone Q1, the Q1 hybrid and Q2 on all seven previous query sets plus an independent set of 60 three-turn conversations. The seven previous sets are regressions. Leave the independent wording and labels out of model design. Use only normalized text for duplicate detection and file hashes for provenance. All dialogues are synthetic. No user data, model downloads or third-party packages enter the experiment.

Freeze the verifier and its thresholds before replay. Keep the current app and Q1 weights fixed at 82df92f. Train from the mistakes of Q1 copies fitted on other conversations and a separate set of previously unseen training questions. When a prediction is wrong, let its effects propagate to follow-ups. Use only training-side validation conversations to make decisions about the verifier.

Every variant receives an independent SQLite chat with the same purchases. The current parser uses the real send path. The learned variants operate on questions only and must pass the same accounting, evidence, restart and no-write checks as Q1. No changes to purchase detection, confirmation or the shipping app.

Aim for at least 98% exact turns, answer precision and recall on each dataset. Also report incorrect answers, appropriate clarifications, missed answers, follow-ups and fully correct conversations. A wrong calculation, item, period or comparison operand counts as an error even when the total happens to match. Compare each alternative against the Q1 hybrid on the same dialogues and report uncertainty by resampling whole dialogues. Keep historical, validation and independent results separate.

## How Q2 works

The verifier uses two regularized logistic regressions written in Swift. The first estimates whether the available fields can answer the question. Its inputs include the words remaining after replacing item names and dates, references to previous answers, agreement between the parser and Q1, and evidence for constraints such as payment method, transaction size and grouping. The second checks whether each proposed calculation matches the request. It scores the operation, item and date selections, both comparison operands, the role of prior answers, and the proposal's rank and source. Both models use deterministic full-batch Adam for 240 iterations with weights rounded to five decimal places.

Candidate generation keeps the original parser and Q1 hybrid suggestions and up to five executable Q1 interpretations. The candidate verifier is trained on supported questions. During inference it scores proposals that pass the first check. An explicit command follows the command parser. Unresolved numeric constraints and references with no antecedent trigger clarification. When the parser finds both known and missing labels in a coordinated request, Q2 keeps the parser's selection. No guarantee is possible when both routes fail to detect a term. English cue lists and guardrails remain part of the design. Learned scores do not have a calibrated probability interpretation.

The verifier never supplies an amount, selects a receipt by ID, or writes an expense. The test harness passes a structured query to the same SQLite answer code the app uses. During replay each variant sees only its own prior predictions. The harness verifies contributing purchases, dates, amounts, comparison differences, outstanding work and frozen answers after reopening the database.

## Training data

- For 2,816 turns in the original Q1 training data, fit five copies of Q1. Keep entire conversations with the same normalized opening together. Exclude any other training conversation containing a matching turn from that fold's fit. Every original conversation is a prediction target exactly once.
- Run the frozen Q1 model on another 1,762 synthetic training turns it never saw. They include 258 separately AI-authored turns, 714 generated turns contrasting similar supported and unsupported questions, and 790 turns about group, owner and period references. The last group was added after inspecting validation errors.
- Replay both hybrid and standalone histories when they differ, splitting the example weight between them. Use gold labels only to mark answerability and exact candidate matches. The 4,578 training turns yielded 4,966 answerability samples and 19,620 candidate samples. The hybrid made 674 incorrect proposals and missed 168 answerable turns on this purposely difficult training mix.
- The 316 validation turns belong to 121 other conversations. They influenced the feature design, generation and decision thresholds. They measure development progress only. The [manifest](split.json) records hashes and sizes. Training and validation exclude complete dialogues with a normalized utterance in any scored test set.

## Frozen selection

Q2 reached 314/316 exact validation turns, including 69/69 required clarifications and 245/247 correct answers. The two remaining requests were deferred. The support logit must be at least 0.5 when there is evidence of a constraint and 0 otherwise. The best candidate logit must exceed −1.5. Both thresholds and all weights are fixed before benchmark replay. A second fit produced identical bytes. The SHA-256 of the verifier is 467388e3a154d0e546d9b11b69db931b30e08dc79bceaa03cc07df65eb45e547.

## Reproduce in the cloud

Run `bash Scripts/query-verifier.sh check` from the repository root with Swift 6, SQLite, zlib headers and Python 3.12. The script regenerates the manifest, trains five Q1 copies and both verification models, compares the weights byte for byte, runs the counterfactual checks, replays all four routes, verifies the 21 original baseline rows and reproduces the [metrics](metrics.md) and [candidate counts](coverage.tsv). Generated files stay under `.build/query/q2`.

For a faster replay with frozen weights run `bash Scripts/query-verifier.sh compare`. Use `fit` for training and validation only. The published comparison used Swift 6.2.4 on Linux. Training and evaluation require no GitHub Actions, hosted APIs, real receipts or Apple Intelligence.
