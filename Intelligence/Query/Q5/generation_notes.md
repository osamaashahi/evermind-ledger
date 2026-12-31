# Q5 synthetic training conversations

`generate(family, count, seed)` uses a local Python random generator. Each call yields
`count` distinct dialogues of three to five turns. Increasing the count preserves
the previous prefix, so candidate runs can share the first examples. The caller
assigns dialogue IDs and writes one row per turn, with the text followed by the
five fields understood by `Corpus.train`.

Every label comes from the scenario's intended state, independently of model
predictions. The generator reads no files. Vocabulary follows the training ledger
and its supported calendar windows. An asterisk in the item field includes all
items. A clarification has four dashes. Comparisons keep both scopes in order.

| Family | What changes across turns |
| --- | --- |
| period | A vague time needs clarification. A concrete date restores the pending request. |
| withdraw | A date or item change preserves an unsupported filter until explicit withdrawal. |
| operation | A supported metric replaces an unsupported one for the original selection. |
| compare | Edit one side, swap, change both periods, or switch to a combined total. |
| items | Include, replace and remove individual items without dropping other selections. |
| unsupported | Pair similar answerable and unsupported questions and vary their order. |
| followup | Refer to prior payments by pronoun and change the operation or scope. |
| reset | Start an independent query or cancel an unresolved one and leave no antecedent. |

These examples are synthetic and share phrasing. Uniqueness applies to whole
dialogues within one call. It does not imply statistical independence, human
authorship or separation from other datasets. The caller handles cross-split
screening before fitting.
