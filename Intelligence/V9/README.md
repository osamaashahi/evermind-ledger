# V9 public training and evaluation data

Keep [train.csv](train.csv), [dev.csv](dev.csv) and [public.csv](public.csv) with [credits.csv](credits.csv) when sharing. Each public excerpt or adaptation is licensed under the [CC BY-SA 3.0](https://creativecommons.org/licenses/by-sa/3.0/) or [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/) license identified in its credit row. Retain the author, links, applicable titles, revisions where available, changes and license information. Preserve share-alike terms on adaptations. Rights remain with the original authors. No endorsement is implied. See [Stack Exchange licensing](https://stackoverflow.com/help/licensing).

## Provenance

We used archived questions and answers from [Travel](https://github.com/BorkowskiMaciej/TravelStackExchange-data-processing/tree/c504070f3b99c9ae5c11661d8de97f3564a3e9f5/Data) and questions, answers and comments from [Bicycles, Lifehacks and Beer, Wine & Spirits](https://github.com/AntoniKedzierski/StackExchange-Analysis-Python/tree/58a5a3e430716f72098d86e49ce549c739627e3f/data). The Travel posts and recorded edits predate August 2021. The other three snapshots predate 2021. Dates, public profiles and community context support likely human authorship. Identity, authenticity and transactions are unverified. These authors did not submit entries to Evermind.

AI selected passages containing payment language, prices, amounts, plans and controls, excluding quoted blocks, community-owned posts and unidentified contributors. Each excerpt is a continuous clause or sentence after HTML removal, entity decoding and whitespace normalization. Source offsets are zero-based and half-open. Comments link directly to the thread and lack public revision histories. Public attribution can identify contributors. Use credit metadata only for attribution and auditing.

AI annotations reflect only the excerpt. A second AI reviewed a sample of training labels. These provisional judgments need independent human review. Neither the sampling distribution nor the prevalence of purchases is representative of app use. The separate [blind.csv](blind.csv) contains AI-authored English examples from a writer without access to earlier benchmarks or models.

## Split

Group by the network account where available, falling back to profile URL. Compute SHA-256 of UTF-8 V9/ followed by this identifier. Take the first eight hex digits as an integer modulo 100. Values below 65 train, 65 through 79 tune, the rest test. Each source post contributes at most once. Connected threads, editors and unidentified alternate accounts can recur. Five candidates linked to previous public profiles were excluded. Check text against all earlier inputs and within V9 using the V5 canonical and masked signatures. Preserve the held-out partition as published.

## Training and comparison

Use Python 3.12 and g++ with C++17 support on a little-endian CPU. The reference run used Linux x86-64. No package installation, GPU, Apple model, API key or network access is necessary to replay the frozen results. Start at the repository root with a new output directory and new HTML filenames.

~~~sh
python3 -BS -m unittest discover -s Intelligence -q
python3 -BS Intelligence/v9_evaluate.py --check --export results-v9
python3 -BS Intelligence/v9_diagnose.py results-v9 --check
python3 -BS Docs/IntentLab/v9_report.py Evermind-Results-V9.html
python3 -BS Docs/IntentLab/neural.py Evermind-Try-V9.html
~~~

Open the results page in a browser to select a task and compare versions. The separate, larger tester loads the V8 dependencies and both V9 networks locally. It needs JavaScript and DecompressionStream. No ledger changes occur. The browser and research code copy the original text, including its separators. Neither performs currency conversion or resolves locale-dependent ambiguity.

To verify training from scratch, use the following commands. Exact binary reproduction assumes the same compiler, standard math library, CPU arithmetic and Python version. The compiler disables fused multiply-add contraction. The executable runs a finite-difference gradient check when built.

~~~sh
tmp=$(mktemp -d)
python3 -BS Intelligence/v9_data.py
python3 -BS Intelligence/v9_augment.py --check
python3 -BS Intelligence/v9_network.py "$tmp/engine" build
python3 -BS Intelligence/v9_network.py "$tmp/engine" control --check
python3 -BS Intelligence/v9_network.py "$tmp/engine" neural --check
python3 -BS Intelligence/v9_check.py --control --check
python3 -BS Intelligence/v9_check.py --check
~~~

The [synthetic contrasts](contrasts.csv) add 880 rows to both conditions. The generator samples item strings from older V8 training data. These rows exercise prices, durations, quantities, sizes, other payers, plans and quotes. They are separate from both the public material and the AI blind test.

To reselect development settings or regenerate the independent baseline vectors, supply the original reviewed independent submission, including predict.py and model_weights.json. Pinned file hashes prevent substitution. Omitting --check writes new artifacts. The stored replay does not execute that submission.

~~~sh
SOURCE=../evermind-intent-classifier-deliverable
python3 -BS Intelligence/v9_train.py --source "$SOURCE" --check
python3 -BS Intelligence/v9_evaluate.py --source "$SOURCE" --check
~~~

## Source verification

The offline verifier checks credit coverage, labels' source text hashes, licenses, dates and split isolation. The optional reconstruction uses the pinned public snapshots. Keep downloaded raw files outside the project. They contain unrelated profile data. No raw dump is needed for training or evaluation.

~~~sh
python3 -BS Intelligence/V9/verify_sources.py
tmp=$(mktemp -d)
mkdir "$tmp/people" "$tmp/pool"
travel=https://raw.githubusercontent.com/BorkowskiMaciej/TravelStackExchange-data-processing/c504070f3b99c9ae5c11661d8de97f3564a3e9f5/Data
for table in Posts Users
do
  curl --fail --location "$travel/$table.csv.gz" -o "$tmp/people/$table.csv.gz"
done
pool=https://raw.githubusercontent.com/AntoniKedzierski/StackExchange-Analysis-Python/58a5a3e430716f72098d86e49ce549c739627e3f/data
for site in beer bicycles lifehacks
do
  for table in Posts Users Comments
  do
    curl --fail --location "$pool/$site/$table.csv" -o "$tmp/pool/data_${site}_${table}.csv"
  done
done
python3 -BS Intelligence/V9/verify_sources.py --sources "$tmp"
~~~

See the [protocol and findings](../../Docs/IntentV9.md), [development sweeps](../Results/v9_validation.json), [evaluation](../Results/v9_evaluation.json) and [failure counts and paired uncertainty](../Results/v9_diagnostics.json).
