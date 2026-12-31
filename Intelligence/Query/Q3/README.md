# Q3 joint query experiment

## Results

**Keep Q3 outside the app.** Q3 improved recognition of requests that need clarification. It still returned 60 wrong financial answers and missed 44 answerable requests. The goal was at least 98% exact turns, answer precision and answer recall on **each** dataset. Q3 met that threshold on Holdout, Fresh, Legacy and Blind, four of the ten sets.

The [complete comparison](metrics.md) includes every dataset, paired intervals, failure types and public annotation groups. The [counts](results.tsv) cover 7,290 turn evaluations across five approaches. We froze the two new fixtures in 388b3e1, then froze the model and policy in 0cad9ed before scoring. All 32 prior baseline rows reproduced byte for byte. Each route got a separate SQLite copy for each dialogue. We verified that payments stayed unchanged and that returned receipts, amounts and historical answers agreed with the **predicted** selections, including after reopening. These checks passed even when the selection itself was wrong.

| All ten sets | Exact turns | Answer precision | Answer recall | Wrong answers | Supported requests deferred |
| --- | ---: | ---: | ---: | ---: | ---: |
| App | 1,168/1,458 (80.11%) | 89.93% | 80.76% | 110 | 170 |
| Q1 alone | 1,252/1,458 (85.87%) | 86.67% | 90.87% | 170 | 36 |
| Q1 hybrid | 1,281/1,458 (87.86%) | 89.22% | 92.60% | 136 | 41 |
| Q2 | 1,306/1,458 (89.57%) | 90.87% | 93.26% | 114 | 38 |
| Q3 | 1,354/1,458 (92.87%) | 94.96% | 92.93% | 60 | 44 |

An exact turn is either a correct full selection or an explicit clarification when required. Precision divides correct answers by answers given. Recall divides them by 1,216 answerable turns. A wrong operation, item, date or comparison order hurts both. Across the combined fixtures Q3 had 52 more appropriate clarifications than Q2 and **four fewer correct financial answers**. Of the 54 fewer wrong answers, 52 came from answering fewer unsupported questions. Wrong answers on supported requests dropped from 44 to 42. These pooled ratios depend heavily on the mix of questions.

### Human-written questions

On all 150 English CLINC150 spending history requests, Q3 scored 139/150 against Q2's 89/150. Q3 got 88/93 required clarifications and 51/57 supported questions right. Q2 got 37/93 and 52/57 respectively. This one-turn improvement was concentrated in missing time windows (43/43 vs 9/43) and missing comparison standards (22/22 vs 7/22). The paired difference was +33.3 percentage points with a 95% bootstrap interval of +26.0 to +41.3. Q3 still answered five unsupported questions, selected the wrong operation twice, selected the wrong item once and declined three answerable questions.

Crowd workers wrote the English questions. The ledger, date and Evermind answer labels were supplied for this experiment, with AI review only. The public annotation guide and types of unsupported requests were known during development. The wording was reserved from query training. In a separate earlier intent experiment 92 questions appeared in training and 29 in testing. Of the remaining 29, only one needs a financial answer. This is a public diagnostic with substantial prior exposure and no follow-ups. See the [source, license and decisions](APublic.md).

### Conversations

On the 180 new synthetic turns Q3 scored 136/180 vs 133 for Q2 and 137 for Q1 alone. Q3 gained six turns and lost three relative to Q2. The paired 95% interval for the +1.7 point change was −2.2 to +5.6 points. Both Q3 and Q2 got only 33/60 entire chats right. Q3 handled 50/60 openings and 86/120 follow-ups. In 17 of the 44 errors, an earlier turn in the same chat was already wrong. That association alone cannot establish the cause.

The [candidate audit](coverage.tsv) and [Q2 audit](previous-coverage.tsv) use each system's own predicted history. Across all sets the correct choice was absent in 26 supported turns, down from 35. However, Q3 declined 32 available correct answers against 21 for Q2, and chose a different candidate 28 times against 26. On the new chats Q3 lacked the correct choice on 18 of 156 supported requests, down from 25. Another 12 were declined despite having a correct option and eight were answered with a different option. Holding those histories fixed, a perfect selector would reach at most 138/156 (88.46%) recall. Earlier corrections could change that ceiling. For example, asking for bus ticket payments for the week before this one led to a clarification. The next two questions referenced that week and its items and also failed.

On the eight earlier synthetic sets Q3 fell from Q2's 1,084/1,128 to 1,079/1,128. Across all nine synthetic sets it scored 1,215/1,308 against Q2's 1,217/1,308, with two fewer wrong answers and four more deferrals. The high validation result did not generalize.

### Separating the scorer from the policy

After seeing the locked results we ran [additional controls](ablations.tsv). These are exploratory, in-memory decisions using the same frozen weights, filters, ledger vocabulary and independent predicted histories. The Q2 and Q3 controls match all per-dataset SQLite counts apart from wins and losses, which use Q2 as the reference here. The extra routes have no independent storage replay. They cannot replace the previously selected Q3 result.

| Decision rule | All exact | Correct answers | Precision | Recall | Wrong | Deferred | New conversations | Public questions |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Q2 | 1,306 | 1,134 | 90.87% | 93.26% | 114 | 38 | 133/180 | 89/150 |
| Q2 with Q3 unsupported checks | 1,346 | 1,123 | 94.61% | 92.35% | 64 | 48 | 132/180 | 139/150 |
| Q3 scorer alone | 1,355 | 1,137 | 95.23% | 93.50% | 57 | 46 | 140/180 | 126/150 |
| Q3 scorer with unsupported checks | 1,354 | 1,124 | 96.15% | 92.43% | 45 | 59 | 137/180 | 137/150 |
| Frozen Q3 policy | 1,354 | 1,130 | 94.96% | 92.93% | 60 | 44 | 136/180 | 139/150 |

The public gain can be matched by adding Q3's unsupported checks to Q2. The standalone scorer makes fewer wrong decisions than the combined policy on the new conversations (16 vs 25) and gives one fewer correct financial answer (117 vs 118). Adding the checks to the standalone scorer cuts wrong answers from 57 to 45 overall at the cost of 13 more missed answers. These counts show the cost of a conservative filter. They do not establish a best production route.

### Recommendation

Keep the shipping parser. Prioritize recovering the user's intended item and period across a clarification. Preserve unresolved words as a separate pending question with an explicit lifetime, so an unrelated answer cannot become evidence. When two selections remain plausible, ask a specific question before calculating. Test recovery after a correction, reset, new chat and abandoned question. Keep expense writes entirely separate.

For the next comparison, freeze the standalone scorer with and without the unsupported checks as baselines alongside Q2 and Q3. Collect new human-written multi-turn conversations on fictional receipts with consent and explicit intended scopes, including cases where no answer is possible. Split by author and conversation. Measure candidate availability on the first failure, safe recovery on subsequent turns, recall and wrong answers. Include mixed payment and query routing before considering an app change. Treat all ten current benchmarks as regressions.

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

On [validation](validation.tsv), Q2 scored 342/371, the raw joint scorer 340/371 and the combined Q3 policy 368/371. Q3 answered all 296 supported requests, with 293 correct, and correctly clarified 75/75. Its three errors were a maximum interpreted as a list, a wrong comparison edit and a total interpreted as a comparison. The last two validation columns use Q2 as the baseline. In the benchmark tables the baseline for those columns is the app.

## Reproduction

Use Swift 6, system SQLite, zlib and Python 3.12 from the repository root. Run the following command in the cloud workspace or on a Mac with the same prerequisites.

    bash Scripts/query-joint.sh check

The script verifies the manifests and public extract, refits and compares the weights and validation rows, runs the counterfactual checks and all ten SQLite benchmarks, reconstructs both searches and checks the exploratory controls. It also verifies that all previous baseline and Q2 coverage rows are unchanged. The transient per-turn flags are in `.build/query/q3/results.tsv.turns`. The Q1 and Q2 weights are read from the repository. Their original fitting checks are available separately.

    bash Scripts/check-query-model.sh
    bash Scripts/query-verifier.sh check

Use the fit mode to rebuild the Q3 weights in .build without opening the scored replay. The validate and compare modes use the checked-in weights. Set QUERY_DETAILS=1 for fit or validation diagnostics. The tests above run entirely outside the iOS application.
