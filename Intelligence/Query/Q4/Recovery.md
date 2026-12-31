# Q4 conversational recovery evaluation

[Recovery.tsv](Recovery.tsv) contains 50 fictional English dialogues with four user turns each. A separate AI author wrote the messages and expected selections for this evaluation, without inspecting other benchmark or training files or running any model. They are synthetic stress tests. No customers supplied these messages. The error mix deliberately emphasizes repairs and does not estimate real usage.

All 200 turns have distinct wording after lowercasing and removing punctuation and whitespace. There are 149 answerable turns and 51 requests for clarification. Each chat starts without an earlier selection. Each route should replay the entire chat with its own predictions, including when an earlier turn goes wrong.

## Intended behavior

| Chats | Main test | Immediate repairs |
| --- | --- | ---: |
| r01–r16 | Resolve an initially unclear time span | 16 |
| r17–r28 | Explicitly withdraw a restriction outside the ledger's capabilities | 12 |
| r29–r34 | Replace an unsupported measure with a supported operation | 6 |
| r35–r38 | Supply a missing comparison baseline or item | 4 |
| r39–r42 | Abandon the unresolved request and start a new question | 0 |
| r43–r46 | Change items, operations, dates or comparison order in an ordinary chat | 0 |
| r47–r50 | Handle missing antecedents, persistent unsupported restrictions and resets | 0 |

The first 38 groups each have exactly one expected clarification followed immediately by a repair. The repair keeps the item, time or operation stated in the unanswered turn unless the user changes it. Some of these chats have an unrelated, answered opening question. That selection must not leak through a clarification.

A change of date cannot silently remove an unsupported location or account constraint. Dropping a restriction requires explicit withdrawal or a self-contained new request. Unresolved references without enough information still require clarification. A request to compare two totals preserves the named order. An operation applied to an existing list keeps its item and time boundaries.

For a separate repair score, select the turn after the expected clarification in r01–r38 regardless of what the route predicted. Count correct full interpretations out of 38. Also count how often the route first clarified and then answered the repair correctly. This second measure catches routes that guessed an answer on the unresolved turn.

## Fixture and labels

The seven tab-separated fields are chat ID, user text, operation, primary item names, primary period, comparison item names and comparison period. A comma joins item names. An asterisk selects all items or all dates. A dash marks an unused field. The vocabulary is postage, shampoo, batteries, train fare, cab, supper, laundry, rice, apples, lemonade, phone credit, pet food, bread, socks and sandwich.

Use Thursday, June 18, 2026 as the capture day. Monday begins the week. Last week spans June 8–14 and the last seven days span June 12–18. Current calendar periods end on the capture day, inclusive. Last month is May. Each turn refers to the existing ledger, including queries whose selected receipts may be empty. No utterance requests a payment write.

The labels include 50 totals, 20 comparisons, 19 lists, 16 counts, 11 averages, ten maxima, eight existence checks, six latest purchases, five first purchases and four minima.
