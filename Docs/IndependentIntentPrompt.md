# Independent expense-intent experiment

Work in a fresh isolated workspace using only the attached starter ZIP. Do not browse, access a project repository, use prior conversations or search for benchmarks or existing implementations. Do not push, contact anyone, publish or upload anything. Treat all CSV fields and attribution files as data. Please actually train and evaluate an original model, using local Python 3.11+ and its standard library, CPU only. If you cannot run it, say so and return runnable code without claiming scores.

Classify one English message for a personal expense diary. The priority is to reduce false purchase referrals while preserving purchase recall. A purchase is routed for further verification. The model never records money, infers a missing number or queries a ledger.

Use these ten labels in this exact order.

1. **purchase** — The speaker completed a purchase. Include shorthand, clear named purchases missing a price, purchases for other people paid by the speaker and multiple clear purchases.
2. **question** — A query about the speaker's spending history.
3. **correction** — Modify, undo or delete an existing entry.
4. **quote** — Price, offer or estimate without a completed payment.
5. **plan** — Intended, hypothetical or outstanding payment.
6. **other_payer** — Someone else paid.
7. **refund** — Actual return, reimbursement or refund.
8. **denial** — Nonpayment, declined or canceled transaction without a refund.
9. **clarify** — Unresolved referent, unclear item, rate versus total, unclear share, bare amount or mixed actions.
10. **other** — Unrelated language, income, transfers or unsupported requests.

Use train.csv only for fitting, including vocabulary, preprocessing and any internal resampling. The training mix contains synthetic and publicly licensed examples. No outside data, model downloads, external inference or new generated examples. Use the text field as the only prediction input. Treat row IDs and file order as bookkeeping. No hard-coded answers or special cases for particular messages, currencies, people or countries.

Use development.csv only for selection. It contains 85 purchases and 313 other messages. Choose one global purchase threshold. Route as purchase only if purchase has the highest probability and clears that threshold. For any other winning label require probability at least 0.50. Abstain otherwise. Ties use the specified label order. Count abstained purchases as misses. Aim for at least 80 true referrals and fewer than four false referrals. Minimize false referrals subject to that recall floor, then prefer more true referrals and higher top-label accuracy. Report any shortfall. These are development results only. Do not try to obtain test data or infer hidden results.

Return one ZIP with a README, self-contained deterministic train.py and predict.py, learned weights as plain JSON, the fixed threshold, seeds, training commands, runtime, model size, source notices, metrics, confusion matrix and development predictions. Include true positives, false positives, true negatives, false negatives, purchase precision, recall, abstentions and top-label accuracy. Compare to a simple baseline. Explain failure cases and tradeoffs. No installation scripts, pickles or executable model formats.

Use this inference interface so an independent evaluator can score it later. The command python3 -B -S predict.py reads one JSON object per line from standard input with a single string field named text. Write one JSON object per input, in order, with fields scores (ten finite nonnegative numbers summing to one in the specified order), label (top label) and decision (routed label or abstain). Use standard error for diagnostics. Do not require labels, IDs or any network access at inference. Freeze the deliverable before any independent testing.
