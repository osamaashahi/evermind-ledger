# Reproduce V11

[Protocol](Protocol.md) · [Written forum sources](Sources.md) · [Spoken transcripts](Dialog.md) · [Credits](credits.csv) · [Results](../../Docs/IntentV11.md)

Keep the V11P and V11D excerpts with their individual credits and the source documents above. Retain the applicable CC BY-SA terms, adaptation notices, revisions, attribution and links. The authors and speakers did not submit transactions to Evermind. Forum writing is likely human-written based on origin and date. The separate podcast passages are transcribed speech. The publisher and credited speakers are identified in the accompanying records. No personal ledger was collected.

All 711 passages are selected examples. We separate training (454), development (111) and test (146) by the V9 digest partition applied to source account groups or speaker labels. Historical normalized text, token sequences and number-masked strings are excluded. Different profiles, editors and repeated conversation topics can still link messages. The new test has 12 eligible purchases, so one changed label materially affects recall. The primary labels were assigned by AI before model scoring. The [second reading](../Results/v11_second_read.csv) lists only eligible item and price strings from a separate AI review of all 146 IDs and messages without primary labels or model predictions. Neither set of judgments is independent human ground truth.

## Replay the saved models

Use the repository root on Linux x86-64 with Python 3.12 and g++ supporting C++17. No package installation is needed. The evaluation uses the existing reviewed baseline score vectors, recomputes downstream outputs and compares all historical metrics on their original groups. A full replay uses CPU and several GB of memory. Choose an unused output directory.

~~~sh
python3 -BS -m unittest discover -s Intelligence -q
python3 -BS Intelligence/v11_data.py
python3 -BS Intelligence/v11_evaluate.py --check --export results-v11
python3 -BS Intelligence/v11_diagnose.py results-v11 --check
python3 -BS Docs/IntentLab/v11_report.py Evermind-Results-V11.html
python3 -BS Docs/IntentLab/joint.py Evermind-Try-V11.html
~~~

Open the two self-contained pages in a recent desktop browser with JavaScript and DecompressionStream. The tester loads multiple research models for comparison and never writes to a ledger. Use fictional English examples. Browser memory and latency are unsuitable for estimating device performance.

## Refit on CPU

The two initializations use 15 epochs each. The control retains the V10 training population and fits the new architecture. The full arm adds the two V11 training sources. Training reads no test or development messages. The checker is independently fitted on training messages and candidate boundaries. It has no access to the extractor predictions, IDs, authors, or test text as features.

~~~sh
tmp=$(mktemp -d)
python3 -BS Intelligence/v11_network.py "$tmp/net" build
python3 -BS Intelligence/v11_network.py "$tmp/net" control --check
python3 -BS Intelligence/v11_network.py "$tmp/net" neural --check
python3 -BS Intelligence/v11_verify.py --check
~~~

The build runs finite-difference checks on a shared bill and a complete purchase. Binary weights are little-endian float32 and exact reproduction assumes the same compiler, math library and architecture. Omit --check only to replace the saved artifacts with a new fit. To regenerate development operating points and the three additional baseline vector streams from scratch, supply the original reviewed independent submission containing predict.py and model_weights.json. Their hashes are checked. The primary offline replay above already includes those vectors.

~~~sh
SOURCE=../evermind-intent-classifier-deliverable
python3 -BS Intelligence/v11_train.py --source "$SOURCE" --check
python3 -BS Intelligence/v11_evaluate.py --source "$SOURCE" --check
~~~

## Read the outputs

* intent.csv contains routing measures and available ten-class scores. A purchase decision does not establish an exact expense.
* recognition.csv separates an expense event from eligibility and includes both historical readings where available.
* extraction.csv reports fields and complete proposals. Annotated-only positives cannot estimate incorrect proposals on negatives. Controlled rows substitute another classifier's purchase gate into the frozen V11 hybrid with all downstream settings fixed. The noVerifier and noPrior rows remove evidence at the same thresholds. The verified11 model has its own development cutoff.
* roles.csv compares selected monetary roles across full labels and raw eight-way numerical assignments where those labels exist. numbers.csv gives those fully annotated token positions. The three full V11 variants share raw role predictions.
* cases.csv contains one record per message, decisions, fields and source offsets. Import columns as text. Several tables overlap. Sum only disjoint groups, and never combine development and test results for a performance claim.

[Recipe](recipe.json) · [Development sweep](../Results/v11_validation.json) · [Evaluation and first failing stages](../Results/v11_evaluation.json) · [Error analysis and sensitivity to labels](../Results/v11_diagnostics.json)
