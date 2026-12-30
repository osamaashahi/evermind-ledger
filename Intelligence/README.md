# Evermind Intelligence

A CPU-only research experiment. Only the XCTest bundle receives model files. The app, expense interpreter and SQLite write path never load the classifier. The [label rules and selection protocol](../Docs/IntentResearch.md) define what the scores mean. See [corpus provenance](Data/README.md) before adding data.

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
