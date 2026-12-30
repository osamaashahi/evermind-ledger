# Independent review

Read only the supplied message. Keep its ID and wording unchanged. Work alone and use one row per message. Label what the writer actually said, even if the intended situation seems obvious. Assume a fresh conversation with no earlier turns. Ignore spelling, punctuation and case when interpreting meaning.

| Intent | Evidence in the message | Expected effect |
| --- | --- | --- |
| purchase | Speaker completed a purchase. Include clear expense shorthand and independent purchases. | verify_purchase for clear totals, ask_price if a price is missing |
| question | Request about personal spending history, even with a purchase verb | query_history |
| correction | Edit, undo or delete an existing record, even with a new price | confirm_edit |
| plan | Future, hypothetical or outstanding payment | no_change |
| quote | Estimate, offer or listed price alone | no_change |
| other_payer | Someone else covered the expense | no_change |
| refund | Actual return of money or reimbursement received | review_refund |
| denial | Explicit nonpayment, decline or cancellation without a credit | no_change |
| clarify | Unclear referent, rate alone, unclear share, each versus total, bare amount or mixed actions | ask_details |
| other | Unrelated text, income, transfers or unsupported requests | no_change |

An effect is a recommended next step. Every proposed write needs independent verification. A clear purchase with a missing price is still a purchase. An unresolved unit price needs clarification. Use `clarify` for a real ambiguity in the message. Flag reviewer uncertainty in `notes`.

## Evidence

- Enter a reviewer code. For `payer` choose `self`, `other`, `none` for no current purchase or `unknown`. For `payment_status` choose `settled`, `unpaid`, `declined`, `cancelled`, `credited`, `unknown` or `na`.
- Copy the exact text supporting each `_evidence` field, including spoken numbers, punctuation and case. Leave absent evidence blank. If payment or payer is implied by expense shorthand, say so in `notes`. Never add words to the evidence.
- Put unambiguous numeric values in `amount_values` with a decimal point and no currency sign. Leave missing values blank. Use `amount_basis` to distinguish total, each, rate, share, old, replacement, estimate, credit, unclear or missing. For multiple spans use `|` between values in reading order. Explain pairings or repeated spans in `notes`.
- Enter the specific unresolved issue in `ambiguity`, or `none`. Stop and notify the organizer privately if identifying information appears. Leave that row unlabelled.

Return your completed file privately before discussing any messages. Keep the other reviewer's work, scenario key and predictions hidden until independent review is complete.
