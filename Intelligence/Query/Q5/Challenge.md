# Q5 conversational challenge

This is a synthetic English test set. An independent AI writer composed the conversations from the operation and fixture specification without reading earlier models, training text, benchmark questions or predictions. Human users did not supply these questions. Use it to test a frozen candidate. Keep it out of training, example generation, threshold tuning and candidate selection. Once the results inform a change, treat future runs as regression checks and collect a fresh independent set for the next estimate.

Before scoring, an automated check identified eight questions whose normalized text already occurred in the Q4 training split or prior benchmarks. The writer rephrased only those eight turns, keeping all expected operations, scopes and conversation order unchanged. After Unicode normalization, case folding and word tokenization, the 200 questions are unique and have zero exact matches in Q4 training or tuning, the twelve prior evaluation files reserved by Q5, or Q5 development. This check allows semantically similar questions.

## Evaluation

Read the 200 headerless UTF-8 TSV lines in order. Each line gives the conversation ID, user question, expected operation, primary item scope, primary period, comparison item scope and comparison period. A dash marks an unused field. An asterisk means every item or all time in its respective column. A comma joins a set of item labels. In a comparison the first scope is the reference named first by the user and the second is its counterpart.

Start each conversation with empty dialogue history and the same populated ledger. Anchor dates to Thursday, 18 June 2026. Weeks begin on Monday. The last seven days include the anchor day. Carry the system's actual responses and resulting context forward within the conversation. Never feed expected answers into subsequent turns.

- c01–c25 start with a request that needs clarification. The second question supplies an explicit repair. Check whether the system recovers and keeps the corrected scope.
- c26–c35 open with a named item missing from the ledger. Keep the specific item in the query even if the search finds no payments. Unrelated payments must never become the answer. Follow-ups can retain the absent item or switch scope.
- c36–c50 exercise comparisons, edits to dates and items, topic changes, unresolved references and unsupported constraints.

Compare the full operation and scopes, including both sides for comparisons. A request with an unsupported constraint or unresolved reference requires clarification. Silently dropping that constraint can produce a plausible answer to a different question. The fixture covers read-only questions. It does not establish performance on expense writes, edits to stored records, or human traffic.

Report exact turns and fully correct four-turn conversations separately. Include clarification behavior and recovery after repairs. Inspect empty-result handling independently from plan accuracy because two different scopes can produce the same empty result.
