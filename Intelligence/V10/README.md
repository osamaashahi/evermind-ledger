# V10 data and reproduction

## Public passages

Keep [train.csv](train.csv), [dev.csv](dev.csv), [public.csv](public.csv) and their numeric annotations with [credits.csv](credits.csv). The ID joins every public passage to an author or profile, link, creation date, title where applicable, change notice and license. Original authors retain their rights. Each excerpt and adaptation is offered under the license in its credit row, [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) for 741 or [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) for 237. Preserve attribution, revisions, change notices and share-alike conditions. No endorsement is implied.

The 978 retained public examples come from six Stack Exchange communities. The [Travel snapshot](https://github.com/BorkowskiMaciej/TravelStackExchange-data-processing/tree/c504070f3b99c9ae5c11661d8de97f3564a3e9f5/Data) supplies 481. The remaining 497 include 309 Bicycles, 87 Interpersonal Skills, 80 Lifehacks, 13 Beer, Wine & Spirits and 8 Bitcoin excerpts. We used continuous clauses or sentences after HTML removal, entity decoding and whitespace normalization. All original postings predate August 2021. The dates and community context support likely human origins. We cannot verify identity or actual spending. These are public forum passages selected for payment and number language. They are a poor proxy for the frequency of events in an expense app. Links can identify writers. Never use the attribution as input features.

The 913 author groups are separated by the V9 account hash and fixed split. The 658 training, 113 development and 207 test passages have 613, 105 and 195 author groups respectively. Authors may use multiple profiles. Related threads and editors can recur. Public labels and numeric roles are provisional AI judgments. A training review reclassified a payment to an agent as missing its item. No held-out example was edited based on predictions. The 411 separate blind cases are AI-written. We excluded 14 blind and two public messages for overlap after normalization.

[Contrasts](contrasts.csv) are 1,628 AI-specified template variants for training only. They reuse product strings from V8 training. Each *_roles.csv supplies one space-separated role per numeric token in the original order. The allowed roles are paid, bill, quantity, time, identifier, rate, estimate and other. Blank means no digits. Annotators distinguish reported personal payments from group totals and nonpayable prices. No prices are converted or calculated.

## Reproduce the experiment

Start from the repository root. Reference environment is Linux x86-64, Python 3.12.14 and g++ 14.2.0 with C++17. The training and evaluation use standard libraries only. The binary models store little-endian float32 values. Exact byte comparisons assume the same compiler and math implementation.

### Replay and inspect

Use new output paths. The standard replay reads frozen baseline vectors and recomputes all V10 and legacy decisions. It checks previous statistics against V9 and regenerates six CSVs. Two research pages run locally in a recent browser with JavaScript. The larger tester needs DecompressionStream and loads the older models too. Its memory use does not estimate iOS app requirements.

~~~sh
python3 -BS -m unittest discover -s Intelligence -q
python3 -BS Intelligence/v10_evaluate.py --check --export results-v10
python3 -BS Intelligence/v10_diagnose.py results-v10 --check
python3 -BS Docs/IntentLab/v10_report.py Evermind-Results-V10.html
python3 -BS Docs/IntentLab/roles.py Evermind-Try-V10.html
~~~

* intent.csv compares purchase routing and available intent metrics at each original cutoff.
* recognition.csv separates reported expenses from payment eligibility.
* extraction.csv compares individual fields, records and exact proposals. The controlled rows substitute a classifier's purchase decision for the V10 expense decision with common downstream processing. The ablations leave thresholds unchanged.
* roles.csv includes the eight-way raw neural outputs and three-way comparisons of the amounts actually selected after expense detection. Macro F1 averages over roles present in the reference. Ambiguous duplicated price offsets are skipped on historical rows without token labels.
* cases.csv and numbers.csv contain identifiers and character offsets. Look up the original message by ID. Import as text to retain punctuation and leading zeros. Treat annotated-only subsets as extraction checks conditional on gold events. They cannot measure false proposals on negatives.

See [findings and protocol](../../Docs/IntentV10.md), [model settings](recipe.json), [development sweeps](../Results/v10_validation.json), [all scores](../Results/v10_evaluation.json) and [diagnostics](../Results/v10_diagnostics.json). The [secondary reading](../Results/v10_second_read.csv) lists the only public test messages deemed eligible by a different AI reader shown the ID and text. Reuse the corresponding credits when sharing these labels. Scoring against this reading is a sensitivity check. Primary labels remain frozen.

### Train on CPU

~~~sh
tmp=$(mktemp -d)
python3 -BS Intelligence/v10_data.py
python3 -BS Intelligence/v10_augment.py --check
python3 -BS Intelligence/v10_network.py "$tmp/engine" build
python3 -BS Intelligence/v10_network.py "$tmp/engine" control --check
python3 -BS Intelligence/v10_network.py "$tmp/engine" neural --check
~~~

The compiler disables fused multiply-add contraction. The build command checks gradients numerically in all six parameter groups. For a deliberate refit without comparing to the stored files, omit --check. Training reads no held-out inputs. Both arms start from scratch and fit a new vocabulary. For fresh third-party baseline vectors and development selection only, provide the original reviewed independent submission with predict.py and model_weights.json. Their file digests are checked.

~~~sh
SOURCE=../evermind-intent-classifier-deliverable
python3 -BS Intelligence/v10_train.py --source "$SOURCE" --check
python3 -BS Intelligence/v10_evaluate.py --source "$SOURCE" --check
~~~

### Verify the public sources

The main audit verifies credit joins, source text hashes, insertion order and non-overlap, spend labels, roles and V9 account hash partitions. To verify the excerpts and metadata against the original snapshots, start with the optional download commands in [Pool.md](Pool.md) for the other five communities. Use the same temporary directory in this shell and add the two Travel sources. Do not redistribute unrelated raw profile data with the excerpts.

~~~sh
mkdir -p "$tmp/v9/people"
travel=https://raw.githubusercontent.com/BorkowskiMaciej/TravelStackExchange-data-processing/c504070f3b99c9ae5c11661d8de97f3564a3e9f5/Data
for table in Posts Users
do
  curl --fail --location "$travel/$table.csv.gz" -o "$tmp/v9/people/$table.csv.gz"
done
python3 -BS Intelligence/v10_data.py --sources "$tmp"
~~~
