# V2 corpus

[Experiment plan](../../Docs/IntentV2.md) · [Public data attribution](ATTRIBUTION.md) · [Writing study templates](../../Docs/Study/README.md)

| File | Role | Origin | Rows |
| --- | --- | --- | ---: |
| voices.csv | train | independently AI-authored conversational English | 592 |
| contrasts.csv | train | 173 separately written synthetic contrast pairs | 346 |
| everyday.csv | train | additional synthetic mobile and service scenarios | 400 |
| clinc_train.csv | train | English crowd workers, relabeled CLINC150 | 156 |
| edges.csv | train | synthetic additions after development errors | 201 |
| development.csv | selection | separate synthetic writing task | 198 |
| fresh.csv | evaluation | synthetic author isolated from the other data | 315 |
| clinc_test.csv | public diagnostic | English crowd workers, relabeled CLINC150 | 85 |

Add these training files to the 4,860 V1 slot expansions for 6,555 messages. Development combines 200 V1 validation messages with 198 new ones. No personal ledger or participant records were used. AI authors received intent definitions and class quotas. They are separate writing tasks using the same model family. The fresh author had no access to training text, the app or the other authors' messages. Similarities in vocabulary and style remain possible. There is no independent human purchase benchmark yet.

Before fitting, remove collisions by case and punctuation normalization and by V1 token sequence after number masking. Keep existing splits fixed, then prioritize the public subsets, new training files in table order, development and finally fresh evaluation. Exclude both items of a contrast pair if either collides. This removed 8 of 600 voice rows, 7 of 180 pairs, 0 of 400 everyday rows, 2 of 200 development rows and 5 of 320 fresh rows. After development inspection, we added separate examples covering withdrawals, transfers, ambiguous prices and payer roles. We removed 9 of 210 new rows that repeated a normalized input anywhere in the frozen partitions. This left the evaluation sets unchanged. Original IDs remain stable. No rows were removed based on predictions. The [audit](../v2_data.py) rejects new collisions.

Use Python 3.11+ from the repository root. No packages or network access are required.

~~~sh
python3 -B -S Intelligence/v2_data.py
python3 -B -S Intelligence/v2_train.py --check
python3 -B -S Intelligence/v2_evaluate.py --check
python3 -B -S -m unittest discover -s Intelligence -v
~~~

Training only loads the named training and development files. Evaluation never fits. The original test sets have already informed development and remain regressions. The public test has no purchases. Recall is undefined there and the report leaves it null. Preserve the [attribution](ATTRIBUTION.md) with any redistributed model, data or test assets.
