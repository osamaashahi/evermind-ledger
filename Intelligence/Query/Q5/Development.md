# Q5 development dialogues

These are 80 AI-written English conversations with four user turns each. They were written for Q5 using the training vocabulary and Q4 training conventions, without consulting benchmark fixtures, model code or predictions. They contain no user records. Both halves share an author and scenario design. Results measure development performance on these scenarios and cannot establish accuracy on independent human conversations.

## Split and use

Split by the two-digit suffix within each family. Groups 01–05 provide feedback for error analysis and targeted generation. Groups 06–10 are for candidate selection. Each half has 40 conversations and 160 turns. Keep complete groups together, preserve turn order and clear context between groups. Score follow-ups with the candidate's own previous outputs. Keep both halves out of direct fitting and use separate evaluation data for final reporting. Repeated selection can overfit the selection half.

| Family | Behavior tested |
| --- | --- |
| period | Request a precise date and resume the original query |
| withdraw | Distinguish removing a filter from changing the item or date under that filter |
| operation | Replace an unsupported calculation with a supported one |
| compare | Complete and revise ordered comparisons, including separate dates |
| items | Add, remove and replace members of a combined item set |
| unsupported | Decline unsupported requests through multiple turns and recover on a new request |
| followup | Resolve references and changes of metric within a query |
| reset | Discard stale context on cancellation or a new independent request |

## Format

`Development.tsv` is UTF-8 with no header. Each row has seven tab-separated fields in order, `group`, `text`, `operation`, `items`, `period`, `otherItems`, `otherPeriod`. Items are comma-separated, with spaces retained inside multiword labels. The wildcard `*` covers all items. The second pair of arguments applies only to comparisons, in the user's requested order. Unused fields are `-`. A `clarify` target has four unused arguments. A direct clarification can supply a missing detail from the immediately preceding request. An unsupported restriction still requires withdrawal or a fresh query. Cancellation clears pending details.

There are 320 distinct utterances after lowercasing and treating punctuation and whitespace as separators. The 11 operations include 92 clarifications and 37 ordered comparisons. The family balance is deliberate and does not estimate how often these requests occur in use.
