# Corpus v1

All rows are original AI-written synthetic English. No personal transactions, scraping, cloud inference services or external corpora. Labels follow the [intent contract](../../Docs/IntentResearch.md). Authoring and consistency checks were performed by AI. Human validation remains outstanding.

| Source | Purpose | Rows |
| --- | --- | ---: |
| language.csv | Original conversational patterns | 300 |
| contrasts.csv | Payer, payment state and intent contrasts | 310 |
| phrasing.csv | Additional payment and near-miss patterns after development errors | 200 |
| validation.csv | Model and threshold selection | 200 |
| challenge.csv | Separately authored balanced messages | 240 |
| everyday.csv | Services, family, travel and recurring bills | 260 |
| mobile.csv | Short, dictated or noisy messages | 260 |
| pairs.csv | 130 adjacent pairs with one purchase per pair | 260 |

The first three files contain 810 training families. The generator fills slots six times per family with deterministic values from shared pools. Each occurrence in a message gets a distinct value. Slot values are training inputs only. The scorer has no item list. Price changes alone often leave model features identical. The 4,860 generated messages represent far fewer independent phrasings.

Each file uses a unique ID prefix. Challenge writers worked separately without access to the training examples. Before fitting the final version, collisions were checked across files, with revisions to training, development and duplicate evaluation examples. Validation was used to improve training coverage. No test scores were used in selection. Keep the challenge and Swift corpus out of training and threshold selection. Human examples and a separate fresh test set are needed for future decisions.

Counts by group reflect deliberately constructed scenarios. In particular the paired set is half purchases. A pooled error rate cannot predict how often users will see a mistake.
