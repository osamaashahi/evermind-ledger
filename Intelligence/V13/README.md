# Reproduce V13

[Research results](../../Docs/IntentV13.md) · [Protocol](Protocol.md) · [Proposed iPhone pilot](../../Docs/ConfirmedPilot.md) · [Forum attribution](Forum.md) · [Chat and blog attribution](Dialog.md)

Keep [forum credits](forum_credits.csv), [dialog credits](dialog_credits.csv), [license notices](dialog_notices.json), changes and source documents with the corresponding excerpts and derived labels. The sources are public contributions selected for language about expenses. Neither authorship nor actual payment is verified. Source metadata is excluded from model features. The primary labels and the separate blind reading are AI judgments.

## Offline replay

Start in the repository root. We used Linux x86-64, Python 3.12.14 and g++ 14.2 with C++17. All model training, evaluation and HTML generation use standard libraries. Use fresh paths for exports and HTML files.

~~~sh
python3 -BS -m unittest discover -s Intelligence -q
python3 -BS Intelligence/v13_data.py
python3 -BS Intelligence/v13_evaluate.py --check --export results-v13
python3 -BS Intelligence/v13_diagnose.py results-v13 --check
python3 -BS Docs/IntentLab/v13_report.py Evermind-Results-V13.html
python3 -BS Docs/IntentLab/v13_tester.py Evermind-Try-V13.html
python3 -BS Docs/IntentLab/expense_review.py Evermind-Review-V13.html
~~~

The [evaluation JSON](../Results/v13_evaluation.json) contains the comparison by dataset and the [diagnostics](../Results/v13_diagnostics.json) distinguish proposal errors from review fields. Use a recent desktop browser with JavaScript and DecompressionStream. The offline tester compares V9 through V13 and shows alternative item spans, model scores and the review decision. Use fictional examples. No connection to the iPhone ledger is present.

* intent.csv compares the 31 purchase classifiers on test, development, subset and aggregate views. Their mean would double count messages. Include only disjoint test groups in a pooled test score.
* recognition.csv measures reported expenses and proposal eligibility separately. Older reviewer judgments remain separate.
* extraction.csv gives native extraction results, fields on annotated-only subsets, controlled gates and fixed-setting comparisons. Controlled rows replace the normal V13 decision with a specified intent gate and the same candidate threshold. They cannot establish native extraction performance for pre-V7 classifiers.
* cases.csv gives every decision and original character offset. Use offsets to recover exact text because formula-like CSV fields can have a safety prefix. Import columns as text.
* roles.csv and numbers.csv separate final payment/bill assignments from raw eight-way role classification on the previously annotated numeric positions.

## Refit and select

The [V12 fold generator](../v12_oof.py) reconstructs a vocabulary and two neural models per training fold. The input to the V13 scorer consists of predictions made outside each message's fitting fold. For V12 and V13 public training rows, the two frozen V11 networks have never seen those messages. The control includes V12 examples and excludes V13 examples. Both fits verify the fold manifest and output hashes. The command below rebuilds the folds independently and can take several minutes. A verified working directory from V12 can also be reused.

~~~sh
work=$(mktemp -d)
python3 -BS Intelligence/v12_oof.py "$work/folds" --jobs 3 --check
python3 -BS Intelligence/v13_fit.py "$work/folds" --control --check
python3 -BS Intelligence/v13_fit.py "$work/folds" --check
~~~

See [training counts](training.json) and [control counts](control_counts.json). Files use little-endian float32 for the neural networks and text weights rounded to nine decimal places for the conditional model. Exact hash reproduction assumes the same CPU, compiler and math implementation. Remove --check only for an intentional refit in a separate checkout.

The [development sweep](../Results/v13_validation.json) and fresh historical vectors require the original reviewed third-party submission, including predict.py and model_weights.json. Their hashes are checked. The standard replay above uses the stored vectors without that submission.

~~~sh
SOURCE=../evermind-intent-classifier-deliverable
python3 -BS Intelligence/v13_train.py --source "$SOURCE" --check
python3 -BS Intelligence/v13_evaluate.py --source "$SOURCE" --check
~~~

## Independent labeling

The review page contains only the 39 new test excerpts, source credits, notices and instructions. It includes no model predictions or reference fields. Each reviewer should work independently before seeing the results. The page keeps answers in memory and exports a local JSON file of IDs, decisions and Unicode character offsets. Close or reload the tab to discard answers. It cannot send submissions.

~~~sh
python3 -BS Intelligence/v13_review.py results-v13/cases.csv reviewer-a.json reviewer-b.json
~~~

Supply one or more completed review exports. The scorer reports native proposal results only for exact agreement among the supplied readers. It lists unresolved IDs, including any “Unsure” answer. Resolve disagreements in a separate adjudication pass before treating any new labels as a benchmark. Agreement-only scores can be biased toward easy cases. Keep all reviews separate from fitting. The [frozen second reading](../Results/v13_second_read.csv) predates scoring and uses the original eligible-only CSV format. The optional HTML tool does not modify that reading.
