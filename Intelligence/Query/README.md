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
