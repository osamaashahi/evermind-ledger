# Evermind Intelligence V3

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
