# Evermind Intelligence · first experiment

Status: research only. The Swift scorer belongs to the test target. A prediction cannot start an interpretation, commit an expense, change a preference or alter an answer.

## Question

Can a small, in-house English classifier recognize the speaker's intent before asking an extractor for item and price spans? The preceding [Mac run](Acceptance.md#step-1c--first-live-mac-evaluation--30-december-2026) selected purchase on every raw input. The app still protected the ledger. Keep those checks. A model alone cannot fix the 15 valid purchases deferred even with supplied answers.

## Label contract

Each row is one isolated message. Explicitly targeted replies, confirmations and active corrections need application context outside this experiment. The names below describe a routing suggestion only.

| Label | Meaning | Suggested next step |
| --- | --- | --- |
| purchase | The speaker completed a purchase. Include deliberate shorthand, explicit independent purchases and a clear purchase missing a price. | Extract exact spans, verify the full text and ask for any missing price. |
| question | Query of the speaker's spending history. | Resolve the scope, then query the ledger. |
| correction | Request to edit, undo or remove an existing entry. | Identify the entry and confirm the change. |
| quote | Price, offer or estimate with no payment. | Keep it out of spending. |
| plan | Intended, hypothetical or outstanding payment. | Do not count a planned expense. |
| other_payer | Someone else paid. | Keep it out of the speaker's spending. |
| refund | Actual return, refund or reimbursement. | Review the relationship to the original entry. |
| denial | Explicit nonpayment, declined or cancelled transaction without refund. | Keep it out of spending. |
| clarify | Unresolved price basis, rates, shares, bare amounts, unclear referents or mixed actions. | Ask a targeted question. |
| other | Unrelated conversation, income, transfers or unsupported requests. | Leave the ledger unchanged. |

Treat an explicit correction as an edit even if it names a new amount. A spending query takes precedence over a purchase verb in a question. A completed refund differs from a plan to return an item. Use clarify for a purchase whose price might mean each or total. An abstention is separate from that semantic label. It means the model has insufficient evidence.

## Experiment protocol

1. Author at least 500 synthetic English seed messages. Generate 3,000–5,000 examples inside training only. Keep variants of each seed together. Log provenance and validate labels, placeholders, duplicates and split boundaries. Never import personal ledger data.
2. Compare a count-based baseline and two linear classifiers with different text features. Train on CPU using the Python standard library. No external inference or third-party packages.
3. Use separately authored validation messages to choose the model and threshold. Prefer zero false purchase referrals on validation, then maximize recovered purchases. Break ties using macro F1 across the ten labels. Keep low-confidence purchases out of automatic routing. Report both unthresholded classification and selective routing. A high model score is not a verified probability.
4. Freeze the model before scoring the independent challenge or the 144 existing regression messages. Report false purchase referrals, missed purchases, coverage and confusions, including failures. Keep synthetic tests distinct from future human-written blind evaluation.
5. Export the selected weights and check Swift against Python across every score and decision on the challenge set. Observe the same messages alongside the actual ledger after it settles. The control, verification rules and posting path stay unchanged.

All current examples are synthetic. Similar wording and topics can occur between authors. Human review by independent contributors, private opt-in data collection and device testing are separate requirements before a production decision. Even zero observed errors on a sample would not establish zero risk.
