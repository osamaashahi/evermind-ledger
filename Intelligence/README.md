# Evermind Intelligence

Start with the [Sumrise model handoff](../Docs/ModelHandoff.md) for the deployed V13 suggestion model, Q4 and Q5 research and the remaining work.

[V13 joint purchase and hold model](../Docs/IntentV13.md) · [Refit, compare and review independently](V13/README.md) · [All comparisons](Results/v13_evaluation.json) · [Override and safety analysis](Results/v13_diagnostics.json) · [Pilot decision](../Docs/ConfirmedPilot.md)

[V12 candidate generation and verification](../Docs/IntentV12.md) · [Reproduce V12 and the offline tools](V12/README.md) · [All comparisons](Results/v12_evaluation.json) · [Errors and blinded reviews](Results/v12_diagnostics.json)

[V11 joint extraction and verification](../Docs/IntentV11.md) · [Reproduce V11 and the offline tools](V11/README.md) · [All comparisons](Results/v11_evaluation.json) · [Failure analysis and second reading](Results/v11_diagnostics.json)

[V10 numerical roles and item extraction](../Docs/IntentV10.md) · [Reproduce V10 and the offline tools](V10/README.md) · [All comparisons](Results/v10_evaluation.json) · [Failure analysis and second reading](Results/v10_diagnostics.json)

[V9 neural transaction extraction and public training data](../Docs/IntentV9.md) · [Reproduce V9 and build the offline tools](V9/README.md) · [All comparisons](Results/v9_evaluation.json) · [Failure analysis](Results/v9_diagnostics.json)

[V8 joint transaction selection and public evaluation](../Docs/IntentV8.md) · [Reproduce V8 and build the offline tools](V8/README.md) · [Full comparisons](Results/v8_evaluation.json)

[V7 transaction extraction across 12 variants](../Docs/IntentV7.md) · [Reproduce V7 and the offline labs](V7/README.md) · [Evaluation](Results/v7_evaluation.json) · [Item ranking and failures](Results/v7_diagnostics.json)

[V6 results across ten classifiers](../Docs/IntentV6.md) · [Reproduce V6, V6B and the compact offline tester](V6/README.md) · [Main evaluation](Results/v6_evaluation.json) · [Follow-up](Results/v6b_evaluation.json)

[V5 results across nine models](../Docs/IntentV5.md) · [Reproduce training, grouped validation and the offline lab](V5/README.md) · [Full evaluation](Results/v5_evaluation.json)

[Independent model results and offline replay](../Docs/IndependentIntentResults.md) · [All six models by dataset](Results/independent_evaluation.json)

[Compare V2, both V3 models, V4 and V4B](../Docs/IntentV4.md) · [Reproduce V4](V4/README.md) · [Independent experiment](../Docs/IntentV4.md#independent-experiment)

[Compare V2 and the V3 candidates](../Docs/IntentV3.md) or [reproduce V3 offline](V3/README.md). V3 lives in this research directory and the optional offline report.

## Historical V1 classifier

A CPU-only research experiment. Only the XCTest bundle receives these V1 model files. The app, expense interpreter and SQLite write path never load the classifier. The [label rules and selection protocol](../Docs/IntentResearch.md) define what the scores mean. See [corpus provenance](Data/README.md) before adding data.

From the repo root, use Python 3.11 or newer. No pip packages, model downloads, external inference or access to a personal ledger are needed.

~~~sh
python3 -B -S Intelligence/dataset.py
python3 -B -S Intelligence/train.py --check
~~~

The first command audits the splits. The second fits three candidates, selects from validation alone and compares the selection and trained parameters against the checked-in outputs without changing files. Omit `--check` only when intentionally updating the research model. Training expands 810 seed patterns in memory. Categories, source files and row IDs are never input features. Numeric spans are replaced with a marker. The model does not parse money.

- **bayes** sums smoothed log likelihoods of words and adjacent pairs with class priors.
- **linear** learns ten linear scores with softmax and stochastic gradient descent on the same features.
- **subword** adds character trigrams, short skip pairs and input shape features. This lets it share evidence across inflected words and some spelling variants.

All three output ten scores normalized to sum to one. These are uncalibrated. Validation chooses the lowest tested purchase cutoff with the fewest false referrals, then the most correct referrals. Across models, ties at this operating point favor macro F1 and then smaller vocabulary. Nonpurchase predictions below 0.50 also abstain. An abstention keeps the message available for review. No prediction authorizes a payment.

## Reproduce and inspect

Run the Python unit tests, then reproduce the checked-in model, evaluation and Swift fixtures. These commands use only the standard library. They fail if the generated files have changed.

~~~sh
python3 -B -S -m unittest discover -s Intelligence -v
python3 -B -S Intelligence/train.py --check
python3 -B -S Intelligence/evaluate.py --check
~~~

Use `python3 -B -S Intelligence/inspect_intent.py` to try isolated fictional messages. Type one per line and end with Control-D. It prints the decision and three highest scores without saving the text or opening a ledger.

On a Mac or Linux host with Swift 6 and SQLite, run the test-only Swift classifier and disposable ledger controls.

~~~sh
swift test --filter IntentShadowTests
swift test --filter LedgerEvaluationTests.testUnfamiliarMessagesInOfflineLedger
bash Scripts/evaluate.sh --controls
~~~

The first test checks every score and compares initial parser routes. The second sends all 1,020 unfamiliar messages to separate seeded ledgers with the interpreter unavailable. Only their intents are labeled. The controls compare 144 original messages with expected details, monetary outcomes and questions. The full [live evaluation](../Docs/InterpretationProbe.md) also prints these 144 shadow results on a compatible Mac. It requires explicit opt-in.

[Validation](Results/validation.json) records the model comparison. [Evaluation](Results/evaluation.json) records held-out results and cutoff sensitivity. [Individual predictions](../EvermindTests/IntentResearch/Assets/IntentParity.json) include scores in the label order defined in [dataset.py](dataset.py). Only the 1,020 new cases have ten-class labels. For IDs starting with R, `hold` covers every case where the app must avoid a new purchase, including malformed amounts. Compare these cases on purchase versus hold only.
