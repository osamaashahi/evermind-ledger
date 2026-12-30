# Reproduce V12

[Design and results](../../Docs/IntentV12.md) · [Preregistered tasks](Protocol.md) · [New forum sources](Sources.md) · [New project documentation](Writing.md) · [Credits](credits.csv) · [Project notices](writing_notices.json)

Keep the excerpts and all derived labels with the attribution, license, modification and notice files above. Source authors retain their rights. The research data contains short English writing selected for payment language. A public profile or repository identifies a contributor group. Neither authorship nor the reported transaction can be verified. All new labels, including both item judgments, are AI assessments.

## Replay without network access

Start at the repository root. We used Linux x86-64, Python 3.12.14 and g++ 14.2 with C++17. Python and C++ use standard libraries only. No package installation, iOS build or financial records are required. Use new paths for exports and HTML files.

~~~sh
python3 -BS -m unittest discover -s Intelligence -q
python3 -BS Intelligence/v12_data.py
python3 -BS Intelligence/v12_evaluate.py --check --export results-v12
python3 -BS Intelligence/v12_diagnose.py results-v12 --check
python3 -BS Docs/IntentLab/v12_report.py Evermind-Results-V12.html
python3 -BS Docs/IntentLab/v12_tester.py Evermind-Try-V12.html
~~~

Open the two self-contained HTML files in a recent desktop browser with JavaScript and DecompressionStream. The results page compares tasks and cutoffs by benchmark. Enter fictional English examples on the larger tester page and compare V12 with V9, V10 or V11. The page works offline, has no connection to an account and cannot record a payment. Its memory use and timing do not estimate mobile app performance.

* intent.csv reports purchase routing and available ten-class results. V12 preserves V11 hybrid routing deliberately. The earlier classifier-only models have no native spans.
* recognition.csv separates expense recognition and proposal eligibility and retains the historical reviewer scores.
* extraction.csv includes complete proposals, items, personal payments and shared totals. A controlled row replaces the upstream gate with the named model's purchase decision. Annotated-only subsets check known purchase fields and cannot measure false proposals on non-expenses.
* cases.csv holds decisions, literal fields and character offsets for individual IDs. Import as text. Several aggregate views overlap. Keep development cases out of any test average.
* roles.csv compares projected monetary roles for extracted fields and eight-way raw predictions on earlier fully annotated sets. numbers.csv lists the eight-way positions. V12 reuses V11's role logits.
* [Evaluation JSON](../Results/v12_evaluation.json) contains the above tables, cutoff diagnostics, historical comparisons and an ordered breakdown of proposal failures. [Diagnostics](../Results/v12_diagnostics.json) covers secondary readings, error categories and author-level resampling.

## Training from scratch

The public evaluation and development groups never enter model fitting. A five-way split groups variants by earlier seed, paired examples, normalized duplicates, available contributor IDs and the V9 and V10 contrast templates. Each training message is scored by two new networks fitted on the other four folds. The held-out predictions are temporary files. The committed [manifest](folds.json) records a membership hash, input hashes, model hashes and output hashes. The [training summary](training.json) lists counts and IDs of observed errors used in fitting. The [control](control.json) omits the new public examples. The [full verifier](verifier.json) also learns from real predictions on V12 public training examples using the frozen V11 neural extractor, which has never trained on those messages.

~~~sh
tmp=$(mktemp -d)
python3 -BS Intelligence/v12_oof.py "$tmp/folds" --jobs 3 --check
python3 -BS Intelligence/v12_verify.py "$tmp/folds" --control --check
python3 -BS Intelligence/v12_verify.py "$tmp/folds" --check
~~~

For a deliberate new fit, omit --check to write new artifacts. Always generate the matching fold manifest first. The network files store little-endian float32 values. Exact hashes assume the same CPU, compiler and math implementation. Fold jobs can run concurrently and each has its own scratch directory.

The standard offline replay uses stored baseline vectors, including the three streams for the new messages. Fresh baseline vectors and [development selection](../Results/v12_validation.json) require the original reviewed independent submission with predict.py and model_weights.json. Their file hashes are checked before use.

~~~sh
SOURCE=../evermind-intent-classifier-deliverable
python3 -BS Intelligence/v12_train.py --source "$SOURCE" --check
python3 -BS Intelligence/v12_evaluate.py --source "$SOURCE" --check
~~~

## Blinded sensitivity checks

The [secondary reader](../Results/v12_second_read.csv) received all new test IDs and texts without original annotations or model outputs. The saved labels retain its original selections. The scoring code enforces the primary single-number policy, excluding V12D0160, which contains a price and two resolution dimensions.

To rebuild the item-only review sheet, run the following after the CSV export. Keep the sheet with the applicable source credits. It should only be used for evaluation.

~~~sh
python3 -BS Intelligence/v12_diagnose.py results-v12 --prepare-review review.csv
~~~

A deterministic shuffle conceals the reference side and model side. At most 100 cases are included, only where the reference and the V12 hybrid agree on proposal eligibility and every monetary field but differ on the item. Two separate AI readers judge whether A and B preserve the same item in context, whether they differ or whether the case is uncertain. Neither sees which string came from the model or the other reader's decisions. A secondary sensitivity score accepts only unanimous equivalence. The primary benchmark retains exact strings and every original error. See [reading A](../Results/v12_items_a.csv) and [reading B](../Results/v12_items_b.csv). This check does not establish how users would judge either name.
