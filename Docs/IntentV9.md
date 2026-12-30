# Evermind V9 contextual transaction extraction

## Protocol before training

Primary endpoint is a fully correct transaction proposal. The targets are at least 98% precision, recall, F1 and accuracy, with 99% as the stretch goal. Include holds on eligible transactions as misses. A wrong proposed field counts as a false output and a missed correct answer. Keep all V8 single-payment rules, including one exact numeric personal payment, a known item, and review on shared, uncertain or mixed transactions. Compare numeric copying, recognition, eligibility, reasons, intent and exact proposals separately. No money moves or ledger writes in this experiment.

### Sources and holdouts

Find additional public English text with credible human provenance, reusable licenses, per-excerpt credit and dates. Treat AI annotations as provisional. Keep public material separate from AI-written messages and from any claim of product performance. Exclude overlaps with prior inputs by ID, canonical text, token sequence and number-masked text. Split new public data deterministically by author before fitting or looking at predictions. Keep each post in one split. Target roughly 65% training, 15% development and 20% held-out. Preserve all older test and development sets, including V8's public travel sample, exclusively for evaluation or their original role. Reserve a separate AI-authored blind test. Do not use test data to construct features, fit parameters, select thresholds or decide which components ship in the research model.

### Architecture and comparison

Train an in-house neural encoder on CPU with learned word and subword features, contextual token layers and multiple supervised tasks. Extract exact item and monetary spans from the current message, allowing empty fields. Assess independently learned verification evidence for personal payment, price role and uncertainty. Compare neural predictions alone and combined with previous evidence. Include a controlled training run excluding the new public training rows. The neural model must have an independent end-to-end score even if the development-selected blend gives an older component more weight.

Use development data only for selecting operating points. Minimize shortfalls below 98% in precision, recall and accuracy. Include payload errors and upstream misses when tuning willingness to propose. Freeze weights, settings and scoring code in Git before evaluating either new test. Report regressions on older messages. Compare all frozen historical versions on all applicable datasets, including previous public and Swift fixtures. Distinguish classifiers without native extraction from a common downstream extractor used to compare routing decisions.

### Development decisions at freeze

Initial models trained with 20,725 previous examples and optionally 757 public training rows. On the 193-row public development set the initial hybrid returned 12 correct proposals out of 22 with 24 eligible. Product numbers, sizes and elapsed time were sometimes copied as money. Before testing, we added 880 training-only synthetic examples to both conditions and introduced stricter notation checks. The final hybrid returned 13 correct out of 20 on the same development set. The two changes together improved public development precision and recall. Some earlier development results fell, notably dev7 proposal recall from 92.5% to 86.25%. This comparison was used to choose the final candidate. It does not isolate the effect of either change.

Both final neural conditions use seeds 907 and 947, 14 epochs and the same neural-only operating point selected with the augmented model. The hybrid gives equal weight to V8 and the neural model for intent and expense recognition. It mixes 40% V8 span votes with 60% neural probabilities. Eligibility takes 75% neural evidence and 25% independent verification, multiplied by the lower of the two selected field confidences. Development determined all operating points. The 0.14 cutoff is a score threshold with no probability interpretation. A positive outcome is a candidate for review only. No test-driven selection or deployment is authorized by this experiment.
