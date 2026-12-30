# Independent intent classifier review

**Keep the submitted model for comparison.** It has the highest purchase recall on the earlier benchmark. At its frozen threshold it sends too many nonpurchases to verification to replace V4B for the current precision goal. Neither classifier should post an expense. This experiment changes no app code.

[All metrics and paired counts](../Intelligence/Results/independent_evaluation.json) · [Scoring code](../Intelligence/independent_evaluate.py) · [Original challenge](IndependentIntentPrompt.md) · [V4 protocol and limitations](IntentV4.md) · [Offline replay](#offline-replay)

## What reproduced

The submitted model uses three averaged one-vs-rest fits with Naive Bayes feature weighting, logistic regression and a prior adjustment. Its ten views include word and character sequences, abstract item slots, position and shape. I ran the supplied trainer against the original shuffled starter on Python 3.12.14 with a different hash seed. Training used the same 9,520 examples as V3 combined. The separate 398 development cases selected the threshold. V4 and V4B had 11,062 and 12,332 training messages respectively.

- All 5,756,184 bytes of the submitted weights and all 398 development predictions reproduced exactly. The generated metrics matched except for runtimes. The clean run took 110.41 seconds to fit and 314.32 seconds including development, baseline and cross-validation. The original report measured 62.21 and 166.44 seconds on another machine.
- An independent calculation at **0.5831** reproduced 82 of 85 purchases, three false referrals in 313 negatives, 17 abstentions, 372 of 398 correct top labels, macro F1 of 0.9317 and log loss of 0.2331. All three missed purchases were abstentions. The simple Naive Bayes baseline had 80 true and 46 false referrals. Development was used in selection, so its 96.47% precision and recall do not estimate live accuracy.
- Inference was text only. Reversing all 4,090 evaluation and development inputs left their scores unchanged. All credits matched the starter. No evidence of test examples entering the supplied fit was found. The archive cannot establish which other configurations were tried before submission.
- The submitted scorer uses the Unicode currency-symbol category. The comparison-only baseline explicitly lists four currency symbols. The final tokenizer retains ASCII word tokens, so accented and non-Latin item names in English messages need specific coverage. Normalization for intent must never replace the original payment text.

## Fixed benchmark

The ten earlier datasets contain 1,059 purchases and 1,649 other messages. Recall counts even an abstained purchase as a miss. Precision is the share of purchase referrals that are real purchases according to the research labels. A false referral is a classification error at the entrance to verification. It is not a saved expense.

| Model | Threshold | Found | Missed | False referrals | False rate | Recall | Precision |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V2 | 0.65 | 867 | 192 | 109 | 6.6% | 81.9% | 88.8% |
| V3 public | 0.75 | 883 | 176 | 113 | 6.9% | 83.4% | 88.7% |
| V3 combined | 0.75 | 920 | 139 | 131 | 7.9% | 86.9% | 87.5% |
| V4 | 0.70 | 946 | 113 | 115 | 7.0% | 89.3% | 89.2% |
| V4B | 0.70 | 954 | 105 | 96 | 5.8% | 90.1% | 90.9% |
| Independent | 0.5831 | 988 | 71 | 155 | 9.4% | 93.3% | 86.4% |

**Same training data.** Compared with V3 combined, the independent model recovered 83 purchases and lost 15. It prevented 27 false referrals and introduced 51. The net change was 68 more purchases and 24 more false referrals. It missed the V4 target of at least 25% fewer false referrals with no loss of recall.

**Compared with V4B.** The independent model recovered 63 purchases and lost 29. It prevented 28 false referrals and introduced 87. The net difference of 59 extra false referrals includes 52 on the public language sample. Outside those 800 messages, it found 613 of 659 purchases with 78 false referrals against 605 with 71 for V4B. The paired exact tests on the full benchmark give p = 0.0088 versus V3 combined and p < 0.000001 versus V4B for the increase in false referrals. The sources include repeated authors, shared templates and previously inspected examples. These tests describe this sample and cannot establish effects on users.

## Unseen synthetic messages

Both AI-written sets were withheld from the independent starter. V4B was designed after the first test was opened. Only the second test was unseen for all six models. Do not count either set in the fixed benchmark.

Each result cell gives **purchases found / false referrals**. The other columns count correct top labels before abstention.

| Model | First test, 120 purchases + 180 others | Correct / 300 | Second test, 133 purchases + 223 others | Correct / 356 |
| --- | ---: | ---: | ---: | ---: |
| V2 | 83 / 4 | 251 | 95 / 12 | 293 |
| V3 public | 83 / 3 | 255 | 88 / 12 | 296 |
| V3 combined | 94 / 4 | 262 | 110 / 10 | 314 |
| V4 | 94 / 4 | 263 | 111 / 8 | 314 |
| V4B | 97 / 5 | 260 | 110 / 7 | 315 |
| Independent | 101 / 3 | 269 | 108 / 7 | 307 |

On the first test the independent model gained ten purchases and lost six versus V4B. On the second, it gained seven and lost nine. On that second test each model made seven false referrals, but only four were common errors. The independent model prevented three and introduced three. Its precision was 93.9% and recall 81.2%, against 94.0% and 82.7% for V4B. Neither blind sample establishes a reliable reduction in false referrals. The second set also had higher log loss for the independent model, 0.476 versus 0.348. The claims of improved calibration from prior adjustment would need a comparison with the same fit before adjustment.

## What still goes wrong

The independent model incorrectly referred 69 unclear messages versus 34 for V4B, 26 other-payer messages versus 19, and 11 quotes versus four on the fixed benchmark. The 23 binary-only fixture errors have no comparable fine-grained label. Of its 155 false referrals, 74 scored at least 0.90. A higher threshold alone cannot establish who paid or what was purchased.

| Example | Independent result | What Evermind needs |
| --- | --- | --- |
| “i paid 36” (YF0098) | Purchase score 99.64% | Ask what the payment was for. |
| “lunch was on grandma” (YF0291) | Purchase score 60.33% | Keep the expense off the speaker’s ledger. |
| “I bought two cartons for 30.” (R005) | Purchase score 98.17% | Resolve the missing item. All six models made this mistake. |
| “I saw bread for 3 but paid 7 for tea.” (R006) | Quote | The tea payment needs its own item and price evidence. |
| “How much did I spend on coffee?” (R004) | Question | Read the ledger. No amount can be carried over by this isolated classifier. |

The last three examples belong to the original Mac probe, already counted in the 144 fixtures. This experiment cannot diagnose Apple Foundation Models' earlier generated amount. The independent model produces no amount at all.

## Results by source

Each result is **purchases found / false referrals**. A dash means that class was absent. Several public sources have only provisional labels. Purchase-only samples measure recall alone.

| Set | Purchases / others | V2 | V3 public | V3 combined | V4 | V4B | Independent |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| V2 synthetic | 103 / 212 | 84 / 14 | 82 / 14 | 85 / 7 | 87 / 10 | 89 / 9 | 89 / 5 |
| Earlier synthetic | 260 / 760 | 220 / 31 | 214 / 31 | 233 / 36 | 233 / 37 | 239 / 36 | 242 / 39 |
| Ledger fixtures | 69 / 75 | 57 / 17 | 63 / 22 | 63 / 21 | 64 / 22 | 64 / 20 | 66 / 23 |
| CLINC150 | 0 / 85 | — / 0 | — / 0 | — / 1 | — / 0 | — / 1 | — / 0 |
| Held-out project accounts | 147 / 0 | 127 / — | 146 / — | 146 / — | 146 / — | 146 / — | 147 / — |
| Public language | 400 / 400 | 336 / 37 | 327 / 38 | 333 / 58 | 353 / 39 | 349 / 25 | 375 / 77 |
| Additional Tatoeba | 35 / 0 | 24 / — | 30 / — | 31 / — | 33 / — | 33 / — | 34 / — |
| Stack Exchange | 38 / 0 | 14 / — | 16 / — | 23 / — | 24 / — | 27 / — | 29 / — |
| Hardware descriptions | 7 / 0 | 5 / — | 5 / — | 6 / — | 6 / — | 7 / — | 6 / — |
| NLU++ banking | 0 / 117 | — / 10 | — / 8 | — / 8 | — / 7 | — / 5 | — / 11 |

The [full report](../Intelligence/Results/independent_evaluation.json) includes the four earlier synthetic subsets, public purchases with and without prices, and both development sets. On the extra 328 development messages withheld from the starter, the independent model found 108 purchases with 24 false referrals. V4B found 107 with 15.

## Cross-validation caveats

The internal five-fold scores reproduced, including 88.83% top accuracy, 88.15% macro F1, 0.3717 log loss and 3,340 purchases with 424 false referrals. Several details limit their interpretation.

- Each fold uses **one unquantized fit**. The submitted model averages three seeds and rounds the weights. The trainer selects 0.3444 on the pooled out-of-fold labels and reports routing on that same pool. Its 93.87% recall is below the proportional development floor of 80/85. The independent evaluation uses the submitted 0.5831 throughout.
- The splitter groups certain same-label four-token sequences that occur 2–30 times. Its lowercase token pattern drops the uppercase number marker. Short and common patterns can escape grouping. Mapping the returned folds back to the original training IDs showed 230 of 810 six-row seed families and 678 of 840 V3 contrast pairs crossing folds. Even restricting the check to equal labels and lowercased text with numeric spans masked, 17 repeated patterns totaling 102 rows crossed folds. This is a limitation of internal validation. It does not put any of the 3,364 evaluation rows into training.
- The README’s reported optimal threshold interval describes sampled candidates. The continuous range for the same 82/3 operating point is greater than 0.55911359 through 0.59106297 inclusive at the upper end. The chosen 0.5831 is valid. There is no evidence here that it is the best production threshold.

## Decision

Keep both the independent model and V4B available for offline comparison. The most informative next experiment is to train both approaches on identical data with every seed family, contrast pair and publishing account confined to one partition. Compare them on newly written, independently labeled messages. Evaluate missing items, other payers, quotes and mixed corrections separately. Measure any impact on actual ledger writes before changing the app.

## Offline replay

Use Python 3.12 from the repository root. The checked-in snapshot holds only a row ID and ten scores per line in the [specified label order](IndependentIntentPrompt.md). The first command validates the snapshot, reruns all five existing classifiers, checks the historical results and exports one row per evaluation case. Supply new filenames for exports.

```sh
python3 -B -S Intelligence/independent_evaluate.py --check --review decisions.csv --inputs inputs.jsonl
```

To check the original submission locally, set the path below to its extracted folder. The text-only file includes all 3,364 tests followed by the 726 development cases. Keep it out of training. The browser builder reads only the exact frozen weight file and rejects a different digest. Running without the weights flag builds the original five-model comparison.

```sh
submission="$HOME/Downloads/evermind-intent-classifier-deliverable"
python3 -IBS "$submission/predict.py" < inputs.jsonl > predictions.jsonl
python3 -B -S Intelligence/independent_evaluate.py --check --replay predictions.jsonl
python3 -B -S Docs/IntentLab/v4.py comparison.html --independent-weights "$submission/model_weights.json"
```

To reproduce the fit, generate a local starter and extract its two CSVs. The estimator only needs those two files. Keep the starter and submission notices with derived artifacts.

```sh
python3 -B -S Intelligence/independent.py starter.zip
python3 -m zipfile -e starter.zip starter
PYTHONHASHSEED=999 python3 -BSP "$submission/train.py" --train starter/train.csv --dev starter/development.csv --workers 4 --run-cv --out reproduced
cmp reproduced/model_weights.json "$submission/model_weights.json"
cmp reproduced/dev_predictions.jsonl "$submission/dev_predictions.jsonl"
```

The uploaded ZIP and its Python programs and weights are kept out of the repository. The comparison uses the original model SHA-256 of `2ab3634bae1b608cbc387c1538e95e511c89c16aa5d43a889583bab60d33945d`. The [V3 notices](../Intelligence/V3/README.md) and [CLINC150 attribution](../Intelligence/V2/ATTRIBUTION.md) cover the underlying public training examples.
