# Evermind Intelligence V3

**Keep V3 in research.** Both new models recognized 146 of 147 priced purchases from unseen software publishers. On an older set of mixed language examples, the combined model referred 58 nonpurchases, up from 37 with V2. The classifier suggests messages for verification. This experiment measures neither extraction accuracy nor money saved to the ledger. No model was added to the app.

[Training inputs and licenses](../Intelligence/V3/README.md) · [Development selection](../Intelligence/Results/v3_validation.json) · [Full comparison](../Intelligence/Results/v3_evaluation.json) · [Run locally](#run-locally)

## What we could source

**1,512 new public examples with prices** met the screening criteria. That leaves a shortfall of 488 against the request for 2,000, even before considering authorship. We cannot verify individual human authorship or independent composition from a public license, profile or commit. The 52 priced rows in the earlier 800-example diagnostic are separate. We also excluded 237 inspected variants that changed the price without adding new wording under the classifier's tokenizer.

| Source | Fit | Evaluate | Evidence |
| --- | ---: | ---: | --- |
| Public software project examples | 1,285 | 147 | 698 projects under 694 publishing accounts. Includes documentation and test inputs. |
| Additional Tatoeba sentences | 0 | 35 | Attributed contributions, including spelled-out prices. |
| Stack Exchange excerpts | 0 | 38 | Mainly travel. Earlier processing removed punctuation and some currency marks. |
| Hardware project descriptions | 0 | 7 | A very small sample of first-person purchase descriptions. |

The software examples came from 672 MIT and 26 Apache-2.0 projects. Of 694 accounts, 624 were assigned to training and 70 to evaluation. No account contributed more than 25 rows. The data contains 123 examples with more than one price. The unit is a message, even when it mentions several payments. Labels and price spans were reviewed by AI. No real ledger histories were collected. No external API or paid panel was used to generate training text.

We trained two candidates from the original 6,555 V2 examples. **V3 public** adds 1,285 public examples for 7,840 messages total. **V3 combined** also adds 840 AI-written pairs for 9,520 messages total. Each pair contrasts a priced purchase with an adjacent intent, such as someone else paying. This gives 2,125 additional training purchases in the combined run, of which 840 are synthetic. The added synthetic text entered training only.

## Results

On the 315 synthetic messages used to evaluate V2, with 103 purchases and 212 other messages, higher precision was the main improvement. This is a known regression set.

| Measure | V2 | V3 public | V3 combined |
| --- | ---: | ---: | ---: |
| Correct top intent | 272 (86.3%) | 273 (86.7%) | 281 (89.2%) |
| Macro F1 | 0.869 | 0.870 | 0.893 |
| Purchase recall | 84/103 (81.6%) | 82/103 (79.6%) | 85/103 (82.5%) |
| Purchase precision | 84/98 (85.7%) | 82/96 (85.4%) | 85/92 (92.4%) |
| False purchase referrals | 14 | 14 | 7 |
| Abstentions across all intents | 19 | 25 | 36 |

Against V2, the combined model recovered eight purchases but lost seven that V2 found. It fixed nine false referrals and introduced two. One newly misrouted message says a roommate paid the Wi-Fi bill. Top-label accuracy counts the highest score before abstention. Routing counts a purchase only when it clears the decision threshold. Reporting one more net purchase without those paired counts would hide the churn.

### Transfer to separately sourced examples

| Sample | Measure | V2 | V3 public | V3 combined |
| --- | --- | ---: | ---: | ---: |
| Held-out software accounts | Purchases referred | 127/147 | 146/147 | 146/147 |
| Additional Tatoeba | Purchases referred | 24/35 | 30/35 | 31/35 |
| Stack Exchange | Purchases referred | 14/38 | 16/38 | 23/38 |
| Hardware projects | Purchases referred | 5/7 | 5/7 | 6/7 |
| NLU++ banking messages | Incorrect referrals | 10/117 | 8/117 | 8/117 |

The first four groups contain only purchases. They cannot establish precision, and the last group cannot establish recall. The first group resembles the training domain, including common shorthand and repeated subject matter. Both new models missed the same hotel stay (Gb5dbf7c3f484). The combined model found 11 Stack Exchange purchases that V2 missed and lost two that V2 caught. The counts are small and the sources have different styles. Do not pool them into a single reliability claim.

### Where V3 went backward

| Earlier sample | Measure | V2 | V3 public | V3 combined |
| --- | --- | ---: | ---: | ---: |
| 800 language examples | Correct top intent | 591 | 585 | 591 |
| Same 800 | Purchases referred | 336/400 | 327/400 | 333/400 |
| Same 800, stated price | Purchases referred | 39/52 | 41/52 | 43/52 |
| Same 800 | Incorrect referrals | 37/400 | 38/400 | 58/400 |
| 1,020 synthetic scenarios | Correct top intent | 871 | 861 | 891 |
| Same 1,020 | Purchases and false referrals | 220 and 31 | 214 and 31 | 233 and 36 |
| 144 ledger fixtures, routing only | Purchases and false referrals | 57 and 17 | 63 and 22 | 63 and 21 |
| 85 CLINC150 nonpurchases | Incorrect referrals | 0 | 0 | 1 |

On the 800, V3 combined prevented six mistakes but introduced 27. Eleven were unrelated messages, seven needed clarification, five described another payer and four were prices without payment. The English verb “spent” can describe time. For example, [Os0358](../Intelligence/V3/language.csv) describes a weekend with friends. Op0793 describes someone else's camera purchase. The original writer credits accompany each case.

A useful next experiment would target these four categories and compare on **new, independently reviewed mixed messages**. Keep the current sets as regressions. Confirm any proposed payment against its original item, price and payer before assessing ledger results. A separately measured decline in wrong entries would matter more than a gain on the purchase-only sample.

### What changed during fitting

The [protocol](https://github.com/osamaashahi/evermind-ledger/commit/b774361) and [synthetic amendment](https://github.com/osamaashahi/evermind-ledger/commit/bafa5a9) preceded fitting. The [inputs and selection code](https://github.com/osamaashahi/evermind-ledger/commit/8248239) and [frozen weights](https://github.com/osamaashahi/evermind-ledger/commit/e3ab902) preceded evaluation.

On 398 development messages both selected models used weight three for the public examples and a 0.75 purchase cutoff. The public model used no feature dropout. The combined model dropped 25% during fitting. It found 80/85 purchases with four false referrals in development. These outcomes compare complete training procedures. Since the best dropout setting changed, we cannot attribute the whole difference between the two models to the generated pairs.

At V2's 0.65 cutoff, V3 combined would find 89/103 purchases with ten false referrals on the 315 and 350/400 with 71 false referrals on the 800. Changing the threshold cannot resolve the underlying ambiguity. The selected 0.75 cutoff was left unchanged after seeing these numbers.

## Run locally

The [offline instructions](../Intelligence/V3/README.md#reproduce-offline) verify the corpora, fit all eight alternatives and reproduce the reports with Python's standard library. Run these additional commands from the repository root with new output filenames.

~~~sh
python3 -B -S Docs/IntentLab/v3.py ~/Downloads/Evermind-Intent-V3.html
python3 -B -S Intelligence/v3_evaluate.py --check --review ~/Downloads/V3-decisions.csv
~~~

Open the HTML in a browser to compare all three classifiers on a fictional message. Toggle the thresholds to separate cutoff effects from model changes. The per-message CSV uses group and ID to join to source text. It covers 2,708 evaluation rows. Offline Chromium reproduced all 8,124 top labels and routing decisions from Python. The maximum difference in reported purchase scores was below 1e-9. Independent runs of the training command reproduced both saved weight files byte for byte. The 144 ledger fixtures supply binary expected routes only.

## Comparison protocol

Test whether adding English examples of completed purchases with an explicit amount improves intent recognition. The target is at least 2,000 independently written messages. Track evidence of authorship separately from the number of texts. A project publishing an example establishes its provenance. It cannot by itself establish who wrote it, whether someone used AI, or whether a user ever submitted it. Report any shortfall. Do not fill gaps with generated messages, slot expansions or real account histories.

### Sources and safeguards

- Retain source links, versions, original credits, reuse terms and literal price spans. Select continuous excerpts without rewriting their language. Exclude declared synthetic collections, code templates, accounts, credentials and personal financial histories. Labels assigned for this experiment require independent review.
- Distinguish contributed writing from published examples in expense software documentation or tests. Keep independent language and discussion archives out of fitting for a separate transfer check. Group examples from related projects by owner and keep owners in one partition. Cap contributions and include a report of source concentration.
- Exclude matches to any V1 or V2 partition or the earlier [public diagnostic](#measures) by normalized text or V2's number-masked tokens. Deduplicate before partitioning. These checks cannot catch all paraphrases.
- Keep research data, model and measurements outside the app. Training and evaluation use only local Python 3.11+ and its standard library. A purchase suggestion never authorizes a ledger write.

### Model selection

Keep the V2 sparse features, eight-epoch optimizer, ten intent labels and other-intent threshold. Use the V2 training partition and the new purchase training examples. Compare modest and full weights on the added positives, with and without feature dropout. Track the effect of the added positives with the original cutoff of 0.65. Select the candidate and operating threshold on the original 398 development examples only. Using only positive additional examples in cutoff selection could artificially improve observed precision.

Use V2's selection rule. Require nonempty referrals with at least 95% observed precision, then prefer higher recall, fewer false referrals and a lower threshold. Rank eligible models by the sum of development accuracy and purchase recall, then macro F1 and fewer false referrals. Freeze the selected weights before scoring held-out sources. Keep the V2 reference unchanged regardless of outcome.

### Measures

Use exactly the same inputs for both classifiers. Report top-intent accuracy, purchase recall, precision, false referrals and abstentions on the 315 synthetic messages used in V2, the original 1,020 messages and the 85 public negative examples. Keep the 144 ledger fixtures as a binary routing check. These sets have already been inspected. Separately compare the earlier 800 publicly sourced language examples with provisional labels. Never use this set as a blind benchmark.

Report purchase recall separately for new positive-only groups. Precision and general intent accuracy cannot be evaluated with these groups. Report paired gains and losses. Distinguish a correctly routed purchase from a correctly extracted item, amount or ledger mutation. Preserve the findings even if V3 performs worse.

### Synthetic supplement amendment

Before fitting or inspecting new predictions, add a second arm with AI-written contrast pairs. This follows the request to try generated training inputs. Each pair contrasts a completed payment with a related message that should stay out of spending. Drop both members if either duplicates another example. Count these separately from publicly sourced examples. Use the same development rule for the public-only addition and the combined addition. Compare both frozen candidates with V2. The public-only name refers to what is added to V2, whose original training mix already contains synthetic messages. The comparison estimates the effect of the whole training and threshold-selection procedure. Also report routing at 0.65 to isolate threshold changes.
