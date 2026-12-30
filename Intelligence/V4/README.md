# V4 inputs

The [protocol](../../Docs/IntentV4.md) defines the recall requirement. All new messages are AI-authored fictional English text. Each writing task received just a brief about the use case, labels, counts and style. The writers had no access to prior examples, other writers' work or evaluation results. They share a model family. This is a test of generalization to different writing tasks and styles. It is insufficient evidence of reliability for real users.

| File | Purpose | Kept | Dropped |
| --- | --- | ---: | ---: |
| language.csv | Training on payer, referent, time and price language | 296 pairs | 4 pairs |
| short.csv | Short mobile phrasing, shorthand and amounts | 296 pairs | 4 pairs |
| spoken.csv | Conversational reports of amounts, services and experiences | 179 pairs | 1 pair |
| development.csv | Model and threshold selection | 328 messages | 2 messages |
| blind.csv | New mixed evaluation, sealed before selection | 300 messages | 0 |

The blind set has 120 purchases and 20 of each other label. Its writer was instructed to include clear purchases with missing prices and direct shorthand. A separate writer prepared development messages. Each training pair contains one clear completed purchase and a related alternative. Stable P/N suffixes identify the members. Gaps reflect filtering. Messages are never model features by ID, file or author.

All earlier partitions have priority over new examples. Within V4, reserve the blind sample first, then development, then training in table order. Reject an example when its case- and punctuation-normalized text or V2 number-masked token sequence repeats. Reject both members of an affected pair. This process cannot detect all shared topic or phrasing patterns. The audit checks all retained examples again. No private ledger, paid collection, live inference or external model packages were used.

The original 9,520 rows are the same partitions used by V3 combined. Retain the [original notices](../V3/notices.json), [source guide](../V3/README.md) and [CLINC150 credits](../V2/ATTRIBUTION.md). The 1,542 new messages bring the training set to 11,062. The 398 original development messages and the additional 328 are never fitted.

## V4B follow-up

The [follow-up protocol](../../Docs/IntentV4.md#v4-result-and-one-separate-follow-up) fixes V4’s winning recipe, including its purchase cutoff. The only change to training is 635 more AI-written pairs, for 12,332 messages. Both earlier evaluations are now known. Three new writing tasks had no access to the repository, predictions or other examples. As before, the authors share a model family. The second blind sample has 133 purchases and 223 nonpurchases after filtering. It takes priority over both sets of additional training pairs. The audit checks content fingerprints and normalized overlap for both experiments.

| File | Purpose | Kept | Dropped |
| --- | --- | ---: | ---: |
| referents.csv | Named purchases versus missing items, unclear prices, rates or shares | 315 pairs | 5 pairs |
| payers.csv | Speaker versus someone else paying | 320 pairs | 0 |
| followup.csv | Second blind test | 356 messages | 4 messages |

## Reproduction

Use Python 3.11+ from the checkout root. Only standard library modules are required. Using fewer worker processes reduces peak memory. Verify the data first, then reproduce the selected model and evaluation. Omit the check flag only when deliberately replacing research output.

~~~sh
python3 -B -S Intelligence/v4_data.py
python3 -B -S -m unittest discover -s Intelligence -v
python3 -B -S Intelligence/v4_train.py --jobs 4 --check
python3 -B -S Intelligence/v4_evaluate.py --check
python3 -B -S Intelligence/v4_followup.py --check
python3 -B -S Intelligence/v4_evaluate.py --followup --check
~~~

The model is for offline research only. Inference applies the learned weights to a single message. An intent prediction cannot extract an amount, authorize a payment, or mutate the app.
