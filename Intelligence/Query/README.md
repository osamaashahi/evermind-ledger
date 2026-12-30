# Q1 conversational query experiment

## Protocol fixed before training

The reference is the Swift chat pipeline at 2aa4a57. The challenger will predict a structured spending question from a single English message, ledger item names, the capture day and prior predicted queries in the same conversation. Compare an in-house learned decoder and a hybrid with the shipped parser. Keep the experiment separate from the app until independently validated. Only SQLite can supply money and evidence.

Use separate synthetic training dialogues. Remove training dialogues that overlap an evaluation utterance after case and punctuation normalization. No evaluation labels enter training. Group the training-only validation split by dialogue. Select the configuration before scoring the independent sets. Replay every conversation from scratch, without feeding correct answers to the next turn. Check dates, item sets, operation and both sides of comparisons together. Measure answered precision, answer recall, clarification, initial turns, follow-ups and whole dialogues. Report incorrect answers separately from abstentions. Verify that neither route changes spending.

| Set | Turns | Role |
| --- | ---: | --- |
| Development | 249 | Existing regression |
| Holdout | 160 | Existing regression |
| Fresh | 120 | Existing regression |
| Unfamiliar | 100 | Existing regression with different items |
| Locked | 120 | Previous independent test, already measured |
| Blind | 180 | New independently authored synthetic test with 15 different labels |

Target 98–99% exact turns, precision and recall. The four older regression sets influenced the shipped grammar, so report them separately from the new test. All data are synthetic. The new set has 60 three-turn dialogues and 21 requests requiring clarification. Its SHA-256 is a7848b093ab8002800d87bed510d5d01d7e2b12e4cfa953fb75b049aaf0d60df.

## Frozen Q1

The final training split contains 2,816 turns in 1,225 dialogues, with 1,800 distinct normalized messages. Sources include 350 AI-authored turns, 1,600 generated turns and 1,216 contrastive turns before exclusions. The 76 validation turns in 11 separate dialogues were used to refine features, training coverage and candidate constraints. The parser got 41 right on validation, Q1 got 74 and the hybrid got 76. These numbers measure tuning progress only.

Q1 uses the ledger's label spellings and calendar to identify item and date mentions. It enumerates legal selections, including edits to the previous two queries, two-sided comparisons and clarification. A conditional log-linear model jointly scores each candidate using shared operation, item, period and context factors. The Swift trainer uses a fixed shuffle, 18 passes of AdaGrad, higher weight for authored examples and averaging over the last nine passes. All 2,816 training targets were reachable. No third-party packages or network calls are needed.

The standalone model uses no parser prediction. The hybrid preserves explicit commands, checks unsupported constraints, generally trusts executable parser results and can recover a scope or a missed question. It requires a score gap of at least 0.5 for fallback from an unresolved question. This gap is a ranking heuristic, not a calibrated probability. Selection and thresholds are frozen before benchmark scoring. Weight file SHA-256 is ded40d177f871b4341097a06f4876c79edf216e9a07aeeb53b898b5fe7c73e38.

The seventh evaluation set, Legacy, consists of the 19 question turns from the original expense fixture. It includes explicit commands and requests for items absent from the ledger.
