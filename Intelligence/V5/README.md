# Reproduce the V5 experiment

[Results and limitations](../../Docs/IntentV5.md) · [Fold audit](../Results/v5_cv.json) · [Selection](../Results/v5_validation.json) · [Nine-model evaluation](../Results/v5_evaluation.json)

Use Python 3.11 or later from the repository root. The reference run used CPython 3.12.14 on Linux CPU, with the standard library only. These files are research assets. Nothing in the app imports the models.

## Replay without the submitted ZIP

~~~sh
python3 -BS -m unittest discover -s Intelligence -q
python3 -BS Intelligence/v5_data.py
python3 -BS Intelligence/v5_folds.py
python3 -BS Intelligence/v5_evaluate.py --check --summary metrics.csv --review decisions.csv
~~~

Choose new paths for the CSV outputs. The evaluation uses the two saved independent score vectors per message in [v5_scores.jsonl](../Results/v5_scores.jsonl), rechecks all 4,090 earlier submitted predictions, scores the local classifiers and compares the full report byte for byte. Each line is an ID followed by the two ten-element vectors in [label order](recipe.json). The optional review CSV omits message text and development. It has 3,841 rows for 13 evaluation sets. The metrics CSV has nine classifiers in each of 25 views. Rates are fractions. Empty rates are undefined. Avoid summing views that overlap. The two diagnostic blends are separate under `controls` in the JSON.

The downloadable review kit also contains all 20 fold prediction files. From the extracted repository, run the following to compare row order, score ranges, fold hashes, paired counts and totals.

~~~sh
python3 -BS Intelligence/v5_cv.py ../oof --check
~~~

## Refit and build the browser lab

Keep the original user-supplied independent archive outside the checkout. Set SOURCE to the extracted directory containing train.py, predict.py and model_weights.json. The reproduction wrapper checks both programs against the reviewed bytes, copies each into an empty temporary directory and runs isolated Python. The original files stay out of Git. The independent trainer is required to regenerate the base weights. The final HTML includes the original weights and runs locally with no network connection.

~~~sh
SOURCE=../evermind-intent-classifier-deliverable
python3 -BS Intelligence/v5_base.py lexical --check
python3 -BS Intelligence/v5_base.py independent --source "$SOURCE" --check
python3 -BS Intelligence/v5_specialist.py --check
python3 -BS Intelligence/v5_specialist.py --expanded --check
python3 -BS Intelligence/v5_train.py --source "$SOURCE" --check
python3 -BS Intelligence/v5_evaluate.py --source "$SOURCE" --check
python3 -BS Docs/IntentLab/v4.py --v5 --independent-weights "$SOURCE/model_weights.json" Evermind-Intent-V5.html
~~~

The first two fits use identical inputs and order. The lexical fit reproduces V4B. The three-seed NB logistic fit keeps the original 0.5831 threshold. The final recipe combines the raw scores of those two fits with the expanded specialist. The browser lab runs all nine classifiers on the same text and embeds aggregate measurements. The original non-V5 lab commands still work.

## Rebuild the folds

Use a new output directory. These commands write per-fold predictions and check them against the published hashes and report. The independent refits take several minutes. The number of worker processes can be reduced with `--workers 1`.

~~~sh
FOLDS=../v5-folds
python3 -BS Intelligence/v5_base.py lexical --cv --output "$FOLDS"
python3 -BS Intelligence/v5_base.py independent --source "$SOURCE" --cv --output "$FOLDS"
python3 -BS Intelligence/v5_cv.py "$FOLDS" --train-specialists
python3 -BS Intelligence/v5_cv.py "$FOLDS" --train-specialists --expanded
python3 -BS Intelligence/v5_cv.py "$FOLDS" --check
~~~

The [splitter](../v5_folds.py) constructs 5,202 connected groups. A common seed family (810 families), contrast pair (2,419 pairs), publishing account (624 accounts), normalized text or masked text joins records transitively. Stratification uses the ten labels and group sizes. Each test fold contains 2,465–2,467 messages. The vocabulary and all learned features are rebuilt inside the corresponding training fold. No threshold is selected on the pooled predictions. The additional specialist pairs are disjoint from every held-out message under the duplicate screens, but share writing styles. This procedure does not estimate performance on a new author population.

## Data sources

Keep the [V4 inputs](../V4/README.md), [public source notes](../V3/README.md), [training licenses](../V3/notices.json) and [V2 attribution](../V2/README.md) with derived data. The base corpus contains 4,964 purchases and 7,368 nonpurchases. Each V5 file below contains newly written fictional English messages from separate AI writing tasks in the same model family. No personal ledger or human study was used. The writers of development and unseen cases were isolated from each other and the repository. The last training round targeted issues observed in development. These messages are synthetic even when they sound conversational.

| Input | Role | Kept | Dropped for overlap |
| --- | --- | ---: | ---: |
| unseen.csv | Blind V5 test | 477 messages | 3 messages |
| validation.csv | Additional selection data | 412 messages | 8 messages |
| clauses.csv | Payer and referent contrasts | 274 pairs | 6 pairs |
| compact.csv | Short entries and quotes | 258 pairs | 12 pairs |
| spoken.csv | Natural spoken phrasing | 280 pairs | 0 pairs |
| quantities.csv | Quantity, unit and total prices | 259 pairs | 1 pair |
| mixtures.csv | Mixed actions, shares and missing items | 246 pairs | 4 pairs |
| settlement.csv | Who paid, transfers and price offers | 229 pairs | 1 pair |

Screening prioritized the blind set, then development, then pairs in the order above. A match on canonical text, model tokens with numbers masked, or canonical number-masked text excluded the entire new message or pair. IDs preserve the resulting gaps. The unseen set was checked mechanically for duplicates and class counts before model selection. The training and selection scripts never load its contents. The [data audit](../v5_data.py) checks disjointness again.

The initial 812 pairs became 1,546 after expansion. The specialist filters both base and extra examples to five labels. This retains 9,017 base rows plus 3,012 of 3,092 additions. The 80 excluded rows are corrections, plans, denials and refunds from spoken.csv. Their positive counterparts are retained. The initial model has 69,714 sparse features, the expanded model 80,225. They use words, span shapes, order, capitalization and morphology with one placeholder for Unicode currency symbols. These features do not parse amounts or guarantee equivalent handling of every Unicode representation. For example, the single-character half and ASCII 1/2 have different slash tokens. Always keep the original text for amount verification.
